<p align="center">
  <img src="./images/ract-no-bg.png" alt="Ract" width="400">
</p>

# Ract

Go in Ruby: parallel blocks, background methods, chans, wait groups and select. No dependencies.

[![CI](https://github.com/thadeu/ract/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/thadeu/ract/actions/workflows/ci.yml)
[![Gem Version](https://badge.fury.io/rb/ract.svg?icon=si%3Arubygems)](https://badge.fury.io/rb/ract)

```ruby
class SalesReport
  include Ract::Async

  def initialize(folder) = @folder = folder

  def by_month
    Ract.all((1..12).map { |month| go { total(month) } })
  end

  def total(month)
    File.foreach("#{@folder}/#{month}.csv").sum do |line|
      _, quantity, price = line.split(',')
      quantity.to_i * price.to_f
    end
  end
end
```

Twelve files, as many at the same time as you have cores, and the totals come back in order.

### Every class, without `include`

Ask for `ract/global` in the Gemfile, and every class and module of the app has `go`, `async def` and `defer`:

```ruby
gem 'ract', require: 'ract/global'
```

```ruby
class SalesReport
  def by_month = Ract.all((1..12).map { |month| go { total(month) } })
end
```

It is optional. In a script, use `require 'ract/global'`. The words are private methods of `Object`, so a method or a
column of yours with the same name wins. In a gem, prefer `include Ract::Async`, which changes only your class.

**New here?** The [documentation](docs/README.md) teaches Ract step by step, with examples that run.

## Table of contents

- [Why?](#why)
- [Install](#install)
- [Two words to start](#two-words-to-start)
- [go](#go)
  - [What a `go` block sees](#what-a-go-block-sees)
- [async def](#async-def)
- [Errors and timeouts](#errors-and-timeouts)
- [Chans](#chans)
  - [Get results as they are ready](#get-results-as-they-are-ready)
  - [A pool of workers](#a-pool-of-workers)
  - [Keep the order](#keep-the-order)
  - [A pipeline](#a-pipeline)
- [Wait groups](#wait-groups)
  - [Limit how many run together](#limit-how-many-run-together)
  - [Wait group and chan together](#wait-group-and-chan-together)
- [Select](#select)
- [Contexts](#contexts)
- [Rails](#rails)
  - [A page with many slow sources](#a-page-with-many-slow-sources)
  - [Waveforms on every core](#waveforms-on-every-core)
  - [Live views](#live-views)
- [Sidekiq](#sidekiq)
  - [One job, many songs](#one-job-many-songs)
  - [Save each result as it is ready](#save-each-result-as-it-is-ready)
  - [How many jobs together](#how-many-jobs-together)
- [Benchmarks](#benchmarks)
  - [Ruby, threads and Ract](#ruby-threads-and-ract)
  - [Reading JSON, next to Go](#reading-json-next-to-go)
- [Go and Ract](#go-and-ract)
- [Good to know](#good-to-know)
- [Contrib](#contrib)
- [Release](#release)

## Why?

**Threads do not make Ruby compute faster.** In a Ruby process, only one thread runs Ruby code at a time. Threads are
great to wait for a database or an API, but four of them still use one core to parse a file. The usual answer is more
processes, and each one loads the whole app again.

**Ractors use every core, but they are hard to write.** The block of a `Ractor.new` sees nothing from outside, not even
`self`, so everything goes in by hand:

```ruby
Ractor.new(@folder, month) { |folder, month| SalesReport.new(folder).total(month) }
```

**Go made this simple.** You write `go` before a call and it runs in parallel. A chan carries the values, and a wait group
waits for the end. Ract brings those words to Ruby, on top of Ractors:

```ruby
go { total(month) }
```

The block sees your variables and your methods, and the errors come back to you.

How much faster? Sixteen waveforms of a four-minute song, only the math in Ruby, on a machine with 4 cores and YJIT
([the code](#waveforms-on-every-core)):

| | Time |
|---|---|
| One by one | 1148 ms |
| `Thread.new` | 1143 ms |
| `go` | 333 ms |

See [the other benchmarks](#benchmarks), with the cases where it does not help.

**When you do not need it:** when the slow part is SQL, HTTP or a command such as `ffmpeg`, threads are enough. Then
`async def` is a short way to write them, and `go` gives little more.

## Install

Ract needs **Ruby 4.1 or newer**.

```bash
bundle add ract
```

## Two words to start

| | Runs in | Use it to |
|---|---|---|
| `go { }`, or `ract { }` | a Ractor, in parallel | **compute**: parse, count, hash, resize |
| `async def` | a Thread, in the background | **wait**: HTTP, database, files |

Both start at once and return a task. `task.value` waits for it and returns the value. `Ract.all` does it for many tasks,
in order, and `Ract.take` is the same method.

`include Ract::Async` gives a class the words `go`, `ract` and `defer`, and `async def`. [`ract/global`](#every-class-without-include)
gives them to every class. `Ract.go`, `Ract.all`, `Ract.make` and `Ract.select` need no include.

## go

Start the work, do something else, and ask for the value later:

```ruby
digest = Ract.go { Digest::SHA256.file('backup.tar').hexdigest }

puts 'this line does not wait'
puts digest.value
```

Many values, in the order of the list:

```ruby
lines = Ract.all(Dir['logs/*.log'].sort.map { |file| Ract.go { File.foreach(file).count } })
```

One big list, cut into pieces:

```ruby
class Prices
  include Ract::Async

  def initialize(tax) = @tax = tax

  def total(items)
    pieces = items.each_slice(50_000).map { |piece| go { piece.sum { |price| with_tax(price) } } }

    Ract.all(pieces).sum
  end

  private

  def with_tax(price) = (price * @tax).round
end
```

Each `go` costs about a tenth of a millisecond, plus the copy of what it reads. So cut the work into big pieces, and never
use one `go` for each item of a long list.

### What a `go` block sees

The block reads local variables, `@variables` and methods, without passing anything by hand. It gets a **frozen copy** of them.

| Inside `go` | What happens |
|---|---|
| Read a `@variable`, a local variable or call a method | works |
| Change a `@variable` or a list from outside | `FrozenError`: return the value instead |
| Use an object that holds a file, a socket or a database record | `Ract::IsolationError`, which names the variable |
| Use a variable that changes after it is set (`n += 1`) | `Ract::IsolationError`: copy it first, `value = n` |
| Use a constant that is not frozen all the way down | `Ractor::IsolationError`: freeze it. For strings, `# frozen_string_literal: true` is enough |
| Use ActiveRecord | does not work: use `async def` |
| Use the task of another `go` | `Ract::IsolationError`: use a chan or a wait group |

The whole object is copied when the block uses a `@variable` or a method of it. Use `go` in small classes.

## async def

The method starts when you call it, and gives a task at once:

```ruby
class Shipping
  include Ract::Async

  CARRIERS = %w[correios jadlog loggi].freeze

  def initialize(zip) = @zip = zip

  def cheapest
    quotes = Ract.all(CARRIERS.map { |carrier| quote(carrier) })

    quotes.min_by { |quote| quote['price'] }
  end

  async def quote(carrier)
    JSON.parse(Net::HTTP.get(URI("https://#{carrier}.example/quote?zip=#{@zip}")))
  end
end
```

Three requests take the time of the slowest one.

- It works with `private`, with `def self.` and with blocks. Inside a subclass, `super` returns a task.
- Each call starts a thread. For thousands of calls, [limit how many run together](#limit-how-many-run-together).

## Errors and timeouts

`value` and `Ract.all` raise the original error:

```ruby
task = Ract.go { Integer('ten') }

begin
  task.value
rescue ArgumentError => e
  puts e.message # invalid value for Integer(): "ten"
end
```

- The error also goes to stderr at once, as with a Ruby thread, so you see it even when nobody calls `value`.
  `Thread.report_on_exception = false` turns the message off.
- `Ract.all(tasks, timeout: 5)` and `task.value(timeout: 5)` raise `Ract::TimeoutError`. The work itself goes on:
  to stop it too, use a [context](#contexts).

`defer` runs at the end of the `go` or of the `async def`, even after an error. The last one runs first:

```ruby
go do
  folder = Dir.mktmpdir
  defer { FileUtils.rm_rf(folder) }

  convert(folder)
end
```

## Chans

A chan carries values from one task to another. As in Go, `<<` waits until there is room or someone to take the value,
and a send to a closed chan raises `Ract::Closed`. A value sent is copied.

```ruby
ch = Ract.make(:chan)

Ract.go { ch << 'ping' }

puts ch.take # ping
```

`Ract.make(:chan, 100)` has room for 100 values before a send waits.

### Get results as they are ready

`Ract.all` waits for everything. With a chan, the fast ones do not wait for the slow ones:

```ruby
files   = Dir['logs/*.log']
results = Ract.make(:chan, files.size)

files.each do |file|
  Ract.go { results << [file, File.foreach(file).count] }
end

files.size.times do
  file, lines = results.take
  puts "#{file}: #{lines}"
end
```

### A pool of workers

Four workers share one list of jobs. `each` ends when the chan is closed and empty:

```ruby
jobs    = Ract.make(:chan, 100)
results = Ract.make(:chan, 100)

workers = 4.times.map do
  Ract.go { jobs.each { |number| results << (number**2) } }
end

10.times { |number| jobs << number }
jobs.close

Ract.all(workers)
results.close

p results.each.sort # [0, 1, 4, 9, 16, 25, 36, 49, 64, 81]
```

Here `results` has room for every value. With less room, take the results while the workers run, as
[here](#wait-group-and-chan-together): workers that wait for room never end.

### Keep the order

A chan gives the values in the order they were sent, and parallel workers end in any order. `Ract.all` puts them back in
order, but only at the end. To use them in order while the others run, send the position too:

```ruby
files = Dir['logs/*.log'].sort
jobs  = Ract.make(:chan, files.size)
pages = Ract.make(:chan, files.size)

files.each_with_index { |file, position| jobs << [position, file] }
jobs.close

4.times { Ract.go { jobs.each { |position, file| pages << [position, File.read(file).upcase] } } }

waiting = {}
turn    = 0

files.size.times do
  position, page = pages.take
  waiting[position] = page

  while (ready = waiting.delete(turn))
    puts ready
    turn += 1
  end
end
```

### A pipeline

Each step works while the next one is busy. The small chans keep the memory low: a fast step waits for a slow one.

```ruby
lines  = Ract.make(:chan, 10)
orders = Ract.make(:chan, 10)

Ract.go do
  File.foreach('orders.jsonl').each_slice(1_000) { |slice| lines << slice }
  lines.close
end

parsers = Ract.make(:wait_group)

3.times do
  parsers.go { lines.each { |slice| orders << slice.map { |line| JSON.parse(line) } } }
end

Ract.go do
  parsers.wait
ensure
  orders.close
end

total = orders.each.sum { |slice| slice.sum { |order| order['total'] } }
```

Send slices, not single lines: each message costs tens of microseconds.

## Wait groups

A wait group waits for many tasks when you do not need their values:

```ruby
wg = Ract.make(:wait_group)

Dir['logs/*.log'].each do |file|
  wg.go { Zlib::GzipWriter.open("#{file}.gz") { |gz| gz.write(File.binread(file)) } }
end

wg.wait
puts 'every file is ready'
```

When one fails, the others finish, and then `wait` raises the first error.

### Limit how many run together

A chan with two places is a limit of two. Each task takes a place, and `defer` gives it back, even after an error:

```ruby
class Backup
  include Ract::Async

  def initialize(files) = @files = files

  def run
    wg    = Ract.make(:wait_group)
    slots = Ract.make(:chan, 2)

    @files.each do |file|
      wg.go do
        slots << true
        defer { slots.take }

        compress(file)
      end
    end

    wg.wait
  end

  def compress(file) = Zlib::GzipWriter.open("#{file}.gz") { |gz| gz.write(File.binread(file)) }
end
```

### Wait group and chan together

The classic Go shape: many tasks send, and one more closes the chan when all of them end.

```ruby
wg    = Ract.make(:wait_group)
words = Ract.make(:chan, 10)

Dir['logs/*.log'].each do |file|
  wg.go { words << File.read(file).scan(/\w+/).tally }
end

Ract.go do
  wg.wait
ensure
  words.close
end

totals = words.each.reduce { |all, count| all.merge(count) { |_, a, b| a + b } }
```

The `ensure` closes the chan even when a task fails. Without it, `each` would wait forever.

## Select

With pattern matching:

```ruby
case Ract.select(jobs, done, after: 5)
in [^jobs, { type: :email, to: }] then deliver(to)
in [^jobs, job]                   then run(job)
in [^done, _]                     then return
in :timeout                       then puts 'too slow'
end
```

`^jobs` means "it came from this chan". For a `@variable`, write `^@jobs`. For a method, `^(jobs)`.

Or with blocks:

```ruby
Ract.select do |on|
  on.take(jobs)   { |job| run(job) }
  on.put(out, 7)  { puts 'sent' }
  on.after(5)     { puts 'too slow' }
end
```

| | `case/in` | block |
|---|---|---|
| Send | `Ract.select([out, 7])`, `in [^out, :sent]` | `on.put(out, 7) { ... }` |
| Do not wait | `default: true`, `in :default` | `on.default { ... }` |
| Closed chan | `in { chan: ^jobs, ok: false }` | `on.take(jobs) { \|job, ok\| ... }` |

## Contexts

A context tells many tasks to stop: after a time, or when someone calls `cancel`. With a block, it is also canceled at the
end of the block, so nobody is left behind:

```ruby
numbers = Ract.make(:chan)

Ract.context(timeout: 5) do |ctx|
  4.times { Ract.go { 1.step { |n| ctx.put(numbers, n) } } }

  ctx.each(numbers).find { |n| n > 100 }
end
```

`ctx.take`, `ctx.put`, `ctx.each` and `ctx.sleep` raise `Ract::Canceled` or `Ract::DeadlineExceeded` when the context ends.
A loop that computes calls `ctx.check`. The work has to ask: a `go` block that never uses the context does not stop.

`ctx.with(timeout: 2)` makes a stricter one inside, and `ctx.on_cancel { ... }` stops what knows nothing of contexts.
[More about contexts](docs/contexts.md).

## Rails

Use `async def` for what waits and `go` for what computes. **ActiveRecord does not work inside `go`**: read the records
before, send plain values, and save after.

### A page with many slow sources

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

### Waveforms on every core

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

### Live views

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

## Sidekiq

Sidekiq runs its jobs in threads, so a job that computes slows the other jobs of the process, and uses one core. With
`go`, it uses all of them, and the other threads go on. `async def perform` is refused: the job would finish before the
work.

### One job, many songs

```ruby
class WaveformsJob
  include Sidekiq::Job
  include Ract::Async

  def perform(album_id)
    songs = Song.where(album_id:, peaks: nil).to_a
    paths = songs.map(&:path)
    peaks = Ract.all(paths.map { |path| go { Waveform.new(path).peaks } })

    songs.zip(peaks) { |song, bars| song.update!(peaks: bars) }
  end
end
```

An error in a `go` reaches `perform`, so Sidekiq retries as usual. But one bad song also loses the work of the good ones.

### Save each result as it is ready

For long lists, save each song when it is done. The retry then does only what is missing:

```ruby
class WaveformsJob
  include Sidekiq::Job
  include Ract::Async

  CORES = 4

  def perform(album_id)
    songs = Song.where(album_id:, peaks: nil).pluck(:id, :path)
    wg    = Ract.make(:wait_group)
    slots = Ract.make(:chan, CORES)
    ready = Ract.make(:chan, songs.size)

    songs.each do |id, path|
      wg.go do
        slots << true
        defer { slots.take }

        ready << [id, Waveform.new(path).peaks]
      end
    end

    close_after(wg, ready)
    ready.each { |id, peaks| Song.find(id).update!(peaks:) }
    wg.wait
  end

  private

  def close_after(group, chan)
    Ract.go do
      group.wait
    ensure
      chan.close
    end
  end
end
```

- `slots` keeps the work at one song per core, and the memory low.
- `ready` has room for every song, so no task waits forever if a save fails.
- The `go` blocks compute, and only `perform` talks to the database, with one connection.
- The last `wg.wait` raises the first error, after the good songs are saved.

### How many jobs together

Each job above uses every core. Five of them together are slower than one after the other, so give this queue one thread:

```ruby
# config/initializers/sidekiq.rb
Sidekiq.configure_server do |config|
  config.capsule('cpu') do |capsule|
    capsule.concurrency = 1
    capsule.queues = ['cpu']
  end
end
```

And in the job, `sidekiq_options queue: 'cpu'`.

## Benchmarks

Ruby 4.1.0 with YJIT, 4 cores, Linux. Run them on your machine: the numbers change with the cores.

### Ruby, threads and Ract

| | Ruby | Threads | Ract |
|---|---|---|---|
| 16 waveforms, math in Ruby | 1148 ms | 1143 ms | 333 ms |
| JSON, 8 × 40,000 lines | 341 ms | 329 ms | 92 ms |
| SHA256 of 8 files of 40 MB | 1484 ms | 1785 ms | 442 ms |
| 20 requests of 50 ms | 1004 ms | 52 ms | 53 ms |
| 400 jobs of 1 ms, 4 workers | 379 ms | 387 ms | 122 ms |
| 2,000 tiny jobs | 0.2 ms | 238 ms | 293 ms |

- **Math and parsing**: Ract uses every core, and threads take the same time as plain Ruby.
- **Waiting**: threads and `async def`, which is a thread, are equal.
- **Tiny jobs**: starting a thread or a `go` costs far more than the work. Use plain Ruby.

`ruby bench/compare.rb`

### Reading JSON, next to Go

8 files with 40,000 customers each. Memory is the peak of the whole process, with one round.

| | Time | Memory |
|---|---|---|
| Ruby | 352 ms | 68 MB |
| Ruby, threads | 391 ms | 85 MB |
| **Ruby, Ract** | **246 ms** | **128 MB** |
| Go, `map[string]any` | 1427 ms | 82 MB |
| Go, `map[string]any`, goroutines | 505 ms | 405 MB |
| Go, struct | 744 ms | 44 MB |
| Go, struct, goroutines | 222 ms | 186 MB |

`JSON.parse` gives hashes, as `map[string]any` does: there, Ract takes half the time of the goroutines and a third of
the memory. With a struct, Go is a little faster, and Ract still uses less memory. This is `encoding/json` of Go 1.27
against the C parser of Ruby. For math in the language itself, Go is much faster than Ruby.

The same files with 4 workers and a channel, line by line in both languages. `total` reads a file and adds the prices:

```go
jobs := make(chan int, 8)
sums := make(chan float64, 8)
var wg sync.WaitGroup

for range 4 {
	wg.Go(func() {
		for file := range jobs {
			sums <- total(file)
		}
	})
}

for file := range 8 {
	jobs <- file
}
close(jobs)
wg.Wait()
```

```ruby
jobs = Ract.make(:chan, 8)
sums = Ract.make(:chan, 8)
wg   = Ract.make(:wait_group)

4.times do
  wg.go do
    jobs.each do |file|
      sums << total(file)
    end
  end
end

8.times do |file|
  jobs << file
end
jobs.close
wg.wait
```

| | Time | Memory |
|---|---|---|
| **Ruby, Ract** | **187 ms** | **175 MB** |
| Go, `map[string]any` | 423 ms | 336 MB |
| Go, struct | 203 ms | 117 MB |

`ruby bench/json/run.rb`

## Go and Ract

| Go | Ract |
|---|---|
| `go f(x)` | `go { f(x) }` |
| `ch := make(chan int)` | `ch = Ract.make(:chan)` |
| `make(chan int, 100)` | `Ract.make(:chan, 100)` |
| `ch <- v` | `ch << v` |
| `v := <-ch` | `v = ch.take` |
| `v, ok := <-ch` | `v, ok = ch.receive` |
| `for v := range ch` | `ch.each { \|v\| ... }` |
| `close(ch)`, `len(ch)`, `cap(ch)` | `ch.close`, `ch.len`, `ch.cap` |
| `var wg sync.WaitGroup` | `wg = Ract.make(:wait_group)` |
| `wg.Go(f)`, `Add`, `Done`, `Wait` | `wg.go { ... }`, `wg.add`, `wg.done`, `wg.wait` |
| `defer f()` | `defer { ... }` |
| `select` | `Ract.select` |
| `context.Background()` | `Ract.context` |
| `context.WithCancel`, `WithTimeout`, `WithDeadline`, `WithValue` | `ctx.with`, with `timeout:`, `deadline:` or `values:` |
| `defer cancel()` | the end of the block of `with` |
| `cancel(cause)`, `context.Cause(ctx)`, `ctx.Err()` | `ctx.cancel(error)`, `ctx.cause`, `ctx.error` |
| `select` with `case <-ctx.Done()` | `ctx.take(ch)`, `ctx.put(ch, v)`, or `ctx.done` in a `Ract.select` |
| `context.AfterFunc`, `context.WithoutCancel` | `ctx.on_cancel { ... }`, `ctx.detach` |

## Good to know

- A message through a chan costs tens of microseconds, and a `go` about a hundred. Use them for work of a millisecond or more.
- Work still running when the program ends is lost. Wait for it with `Ract.all` or `wg.wait`.
- Some gems with C code do not run in a Ractor, or stop every Ractor while they work. Use `async def` for them, or another process.
- After a `fork`, make new chans. The ones of the parent raise `Ract::Error`.

## Contrib

Ract stays small. What connects it to another library, or is useful but too specific, goes to
[ract-contrib](https://github.com/thadeu/ract-contrib), a gem made by the community. It has no contrib yet:
[propose the first one](https://github.com/thadeu/ract-contrib/issues/new?template=contrib.yml).

## Release

Change `lib/ract/version.rb` and commit to `main` with a `tag(...)` subject:

```
tag(patch): fix the select timeout
tag(minor): add contexts
tag(1.0.0): first stable release
```

Once CI is green, the version is tagged, a GitHub release is published with the gem, and the gem goes to RubyGems.
