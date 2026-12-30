---
title: Contexts
nav_order: 8.5
---

# Contexts

A context tells many tasks to stop: after a time, or when someone calls `cancel`. With a block, it is also canceled at the end of the
block, so nobody is left behind:

```ruby
numbers = Ract.make(:chan)

found = Ract.context(timeout: 5) do |ctx|
  4.times { Ract.go { 1.step { |n| ctx.put(numbers, n) } } }

  ctx.each(numbers).find { |n| n > 100 }
end

p found
```

```text
101
```

The four producers would run forever. They stop here, because they wait with `ctx.put`.

## Wait with a context

These work as the ones of a [chan](chans.md), and raise when the context ends:

| With a chan | With a context |
|---|---|
| `ch.take`, `ch.receive` | `ctx.take(ch)`, `ctx.receive(ch)` |
| `ch.each { }` | `ctx.each(ch) { }` |
| `ch << value` | `ctx.put(ch, value)` |
| `sleep(2)` | `ctx.sleep(2)` |

They look at the context first: one that ended never takes another value, even when there is one.

**The work has to ask.** A `go` block that never uses the context does not stop. In a loop that computes, call `ctx.check` now and then.
It costs about a microsecond:

```ruby
Ract.context(timeout: 0.05) do |ctx|
  Ract.go { 1.step { ctx.check } }.value
rescue Ract::DeadlineExceeded => e
  puts e.message
end
```

```text
context deadline exceeded after 0.05s
```

## Why it ended

The error is `Ract::Canceled`, or `Ract::DeadlineExceeded`, which is also a `Ract::TimeoutError`. Give a reason, and it is the `cause` of
the error:

```ruby
ctx = Ract.context
ctx.cancel(IOError.new('the user left'))

begin
  ctx.sleep(60)
rescue Ract::Canceled => e
  puts e.message, e.cause.message
end
```

```text
context canceled
the user left
```

For a time limit, the reason goes with the limit: `Ract.context(timeout: 2, cause: BankSlow.new)`.

To ask without an error, there are `ctx.canceled?`, `ctx.error` and `ctx.cause`.

## A context inside another

`with` makes a context that ends with its parent, or before. It can be stricter than the parent, and never more generous:

```ruby
Ract.context(timeout: 5) do |ctx|
  begin
    ctx.with(timeout: 0.05) { |quick| quick.sleep(60) }
  rescue Ract::DeadlineExceeded
    puts 'the first try was too slow'
  end

  puts "time left: #{ctx.remaining.round}s"
end
```

```text
the first try was too slow
time left: 5s
```

## Values

A context can carry something that every task needs, such as the id of a request. The values are frozen copies:

```ruby
Ract.context(values: { request: 'a1' }) do |ctx|
  child = ctx.with(values: { step: 2 })

  p Ract.go { [child[:request], child[:step]] }.value
end
```

```text
["a1", 2]
```

`ctx.detach` makes a context with the same values that goes on when `ctx` ends, for work that has to finish.

## In a select

`ctx.done` is a chan that closes when the context ends:

```ruby
jobs = Ract.make(:chan)
ctx  = Ract.context(timeout: 0.05)

case Ract.select(jobs, ctx.done)
in { chan: ^(ctx.done), ok: false } then puts 'no more time'
in [^jobs, job]                     then puts job
end
```

```text
no more time
```

## Stop something else

A file, a socket or a library does not know about contexts. `on_cancel` runs a block in the background when the context ends, so you can
stop it in its own way:

```ruby
reader, writer = IO.pipe

Ract.context(timeout: 0.05) do |ctx|
  hook = ctx.on_cancel { writer.close }

  p reader.read
ensure
  hook.wait unless hook.stop
end
```

```text
""
```

`hook.stop` returns `true` when the block will not run anymore. If it returns `false`, the block already started, and `hook.wait` waits for
its end. Do both, as here, before you use the same thing again: a stop that comes late would hit the next one who uses it.

## Stop at a signal

A signal handler cannot send messages, so give the work to a thread:

```ruby
ctx = Ract.context
trap('TERM') { Thread.new { ctx.cancel } }

Process.kill('TERM', Process.pid)
ctx.done.receive
puts 'bye'
```

```text
bye
```
