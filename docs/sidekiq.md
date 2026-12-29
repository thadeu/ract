---
title: Sidekiq
nav_order: 11
---

# Sidekiq

Sidekiq runs its jobs in threads, so a job that computes slows the other jobs of the process, and uses one core. With
`go`, it uses all of them, and the other threads go on. `async def perform` is refused: the job would finish before the
work.

## One job, many songs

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

## Save each result as it is ready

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

## How many jobs together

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

The `Waveform` class is in the page about [Rails](rails.md#waveforms-on-every-core).
