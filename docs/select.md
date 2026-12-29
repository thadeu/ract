---
title: Select
nav_order: 8
---

# Select

`Ract.select` waits for many chans at once, and takes from the first one that is ready. Read the answer with `case/in`:

```ruby
emails = Ract.make(:chan, 1)
songs  = Ract.make(:chan, 1)

songs << 'waltz'

case Ract.select(emails, songs)
in [^emails, email] then puts "email: #{email}"
in [^songs, song]   then puts "song: #{song}"
end
```

```text
song: waltz
```

`^songs` means "it came from this chan". For a `@variable`, write `^@songs`. For a method, `^(songs)`.

When more than one is ready, it picks one at random, so a busy chan does not hide the others.

## Give up after some time

```ruby
answers = Ract.make(:chan)

case Ract.select(answers, after: 0.05)
in [^answers, answer] then puts answer
in :timeout           then puts 'too slow'
end
```

```text
too slow
```

In a loop, `after:` starts again on each turn.

## Do not wait

With `default: true`, it answers at once:

```ruby
jobs = Ract.make(:chan, 1)

p Ract.select(jobs, default: true)
```

```text
:default
```

## Send

A chan with a value is a send. This one sends only when there is room:

```ruby
queue = Ract.make(:chan, 1)

2.times do
  case Ract.select([queue, 'job'], default: true)
  in [^queue, :sent] then puts 'sent'
  in :default        then puts 'the queue is full'
  end
end
```

```text
sent
the queue is full
```

## Closed chans

A closed chan is always ready, with `nil`. To tell it from a real `nil`, ask for `ok`:

```ruby
jobs = Ract.make(:chan)
jobs.close

case Ract.select(jobs)
in { chan: ^jobs, ok: false } then puts 'no more jobs'
in [^jobs, job]               then puts job
end
```

```text
no more jobs
```

Put the `ok: false` line first: `[^jobs, job]` also matches a closed chan.

## With blocks

The same, with one block for each case. It returns the value of the block that ran:

```ruby
jobs = Ract.make(:chan, 1)
out  = Ract.make(:chan)

jobs << 20

result = Ract.select do |on|
  on.take(jobs)   { |job| job + 1 }
  on.put(out, 7)  { :sent }
  on.after(5)     { :too_slow }
end

p result
```

```text
21
```

| | `case/in` | Block |
|---|---|---|
| Take | `Ract.select(jobs)` | `on.take(jobs)` |
| Send | `Ract.select([out, 7])` | `on.put(out, 7)` |
| Time | `after: 5` | `on.after(5)` |
| Do not wait | `default: true` | `on.default` |

`on.put` is new in 1.0.1. Its first name, `on.send`, still works, but it hides the `send` that every Ruby object has.

The block of `on.take` can ask for a second argument, `ok`, which is `false` for a closed chan.
