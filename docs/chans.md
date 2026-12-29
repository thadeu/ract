---
title: Chans
nav_order: 6
---

# Chans

A chan carries values from one task to another. One side sends with `<<`, the other side takes with `take`:

```ruby
ch = Ract.make(:chan)

Ract.go { ch << 'ping' }

puts ch.take
```

```text
ping
```

Many tasks can send to the same chan and take from it. Each value goes to only one of them.

## With room, or without

A chan without a size has no room: `<<` waits until someone takes the value. With a size, it waits only when the chan is full:

```ruby
ch = Ract.make(:chan, 2)

ch << 1
ch << 2 # does not wait: there is room

p ch.len, ch.cap
```

```text
2
2
```

Without room, both sides meet, which is good to keep them at the same speed. With room, a fast sender does not wait for each take.
A third `<<` above would wait forever, because nobody takes.

## Close it

`close` says that no more values come. `each` takes the values until the chan is closed **and** empty:

```ruby
ch = Ract.make(:chan, 3)

3.times { |number| ch << number }
ch.close

p ch.each.to_a
```

```text
[0, 1, 2]
```

What happens on a closed chan:

```ruby
ch = Ract.make(:chan, 1)
ch << :last
ch.close

p ch.receive # a value, and true
p ch.receive # no value: closed and empty
p ch.take

begin
  ch << :more
rescue Ract::Closed => e
  puts e.message
end
```

```text
[:last, true]
[nil, false]
nil
send on closed chan
```

`take` gives `nil` for a chan that is closed and empty. When `nil` can be a real value, use `receive`, which also says if there was one.

**The side that sends closes the chan**, never the side that takes. With many senders, wait for all of them first, with a
[wait group](wait-groups.md#close-a-chan-when-everyone-is-done).

## A value sent is a copy

What you change after the send does not reach the other side:

```ruby
ch   = Ract.make(:chan, 1)
list = [1]

ch << list
list << 2

p ch.take
```

```text
[1]
```

So a file, a socket or a database record cannot go through a chan. Send its path or its id.

## When a take is interrupted

A `Timeout` or a `Thread#kill` can stop a task that waits in `take`. No value is lost: if the chan had already given one, it goes back to
the front, for the next `take`.

```ruby
require 'timeout'

ch = Ract.make(:chan, 1)

begin
  Timeout.timeout(0.05) { ch.take }
rescue Timeout::Error
  puts 'gave up'
end

ch << :kept
p ch.take
```

```text
gave up
:kept
```

- For a moment, the chan can hold one value more than its size.
- When several takes are interrupted at once, all the values come back, but maybe in another order.
- The other side has no such promise: an interrupted `<<` may have sent its value or not.

To wait for a limited time, `Ract.select(ch, after: 5)` is simpler than a `Timeout`. See [select](select.md#give-up-after-some-time).

(Since 1.0.1. In 1.0.0, an interrupted `take` could lose a value.)

## Get results as they are ready

`Ract.all` waits for everything. With a chan, a fast task does not wait for a slow one:

```ruby
results = Ract.make(:chan, 2)

[['slow', 0.3], ['fast', 0]].each do |name, time|
  Ract.go do
    sleep time
    results << name
  end
end

2.times { puts results.take }
```

```text
fast
slow
```

## What it costs

Each message costs tens of microseconds. For many small values, send slices: `list.each_slice(1_000) { |slice| ch << slice }`.

## Next

- [Select](select.md), to wait for many chans at once
- [Patterns](patterns.md), for a pool of workers and a pipeline
