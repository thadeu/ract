---
title: Rails
nav_order: 10
---

# Rails

Use `async def` for what waits and `go` for what computes. **ActiveRecord does not work inside `go`**: read the records
before, send plain values, and save after.

## A page with many slow sources

```ruby
class CustomerPage
  include Ract::Async

  def initialize(customer) = @customer = customer

  def load
    orders, credit, tickets = Ract.all(recent_orders, credit_score, open_tickets)

    { orders:, credit:, tickets: }
  end

  private

  async def recent_orders = @customer.orders.order(id: :desc).limit(5).to_a
  async def credit_score  = Bureau.score(@customer.document)
  async def open_tickets  = Helpdesk.open(@customer.email)
end
```

Each `async def` keeps the `Current` attributes, the time zone and the locale of the caller, and gives its database
connection back at the end. Each one that uses the database needs a connection: keep the pool larger than your Puma threads.

## Waveforms on every core

A player draws one bar for each piece of the song. The numbers come from a lot of plain Ruby math, which is what `go` is
for. The class knows only a path, not a record:

```ruby
# app/models/waveform.rb
# frozen_string_literal: true

class Waveform
  BARS = 160

  def initialize(path) = @path = path

  def peaks
    samples = decode
    size    = (samples.size / BARS.to_f).ceil
    loud    = samples.each_slice(size).map { |slice| Math.sqrt(slice.sum { |s| s * s } / slice.size.to_f) }

    loud.map { |value| (value / loud.max).round(3) }
  end

  private

  def decode
    sound, error, status = Open3.capture3(
      'ffmpeg', '-v', 'error', '-i', @path, '-ac', '1', '-ar', '4000', '-f', 's16le', '-', binmode: true
    )
    raise "ffmpeg: #{error}" unless status.success?

    sound.unpack('s<*')
  end
end
```

```ruby
# app/models/album.rb
class Album < ApplicationRecord
  has_many :songs

  def draw_waveforms
    list  = songs.where(peaks: nil).to_a
    paths = list.map(&:path)
    peaks = Ract.all(paths.map { |path| Ract.go { Waveform.new(path).peaks } })

    list.zip(peaks) { |song, bars| song.update!(peaks: bars) }
  end
end
```

The `go` block uses only `path`, a string. A block that used `song`, or a method of the album, would try to copy the
record.

## Live views

`go` blocks compute, a chan carries the updates, and one `async def` talks to Action Cable:

```ruby
class Import
  include Ract::Async

  def initialize(id) = @id = id

  def run(files)
    counts = Ract.make(:chan, 100)
    screen = show(counts, files.size)

    Ract.all(files.map { |file| go { counts << Lines.count(file) } })
    counts.close
    screen.value
  end

  async def show(counts, total)
    done = 0

    counts.each do
      done += 1
      next if counts.len.positive?

      ActionCable.server.broadcast("import_#{@id}", { done:, total: })
    end
  end
end
```

The `next` skips the updates that already have a newer one waiting, so the browser gets only the latest. A broadcast from
inside `go` does not work, and a chan lives in one process: the cable is what reaches the others.

## Before you deploy

- **Connections:** each `async def` that uses the database needs one. The `pool` in `config/database.yml` has to be larger than
  your Puma threads.
- **Fork:** with Puma workers, make each chan and wait group in the request or in the job, not while the app boots. One made before
  the fork raises `Ract::Error` in the workers.
- **Cores:** each `go` of each request uses a core. For long work, use a [job](sidekiq.md).
