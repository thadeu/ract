---
title: Errors, timeouts and defer
nav_order: 5
---

# Errors, timeouts and defer

## Errors come back to you

`value` and `Ract.all` raise the original error, with its class and its message:

```ruby
task = Ract.go { Integer('ten') }

begin
  task.value
rescue ArgumentError => e
  puts e.message
end
```

```text
invalid value for Integer(): "ten"
```

The error also goes to stderr when it happens, as with a Ruby thread. So you see it even when nobody asks for the value.
Only `Ract::Canceled` stays quiet, because someone asked for it.
`Thread.report_on_exception = false` turns that off.

### When one of many fails

`Ract.all` raises the first error **in the order of the list**, and you do not get the other values. To keep them, rescue inside
the block and return what happened:

```ruby
tasks = ['1', 'two', '3'].map do |text|
  Ract.go do
    Integer(text)
  rescue ArgumentError
    :bad
  end
end

p Ract.all(tasks)
```

```text
[1, :bad, 3]
```

## Timeouts

`timeout:` is in seconds. For `Ract.all`, all the tasks share it:

```ruby
task = Ract.go { sleep(0.3) && :done }

begin
  task.value(timeout: 0.05)
rescue Ract::TimeoutError => e
  puts e.message
end

p task.value
```

```text
not ready after 0.05s
:done
```

As the example shows, **the timeout does not stop the work**. It only stops the wait. To stop the work too, use a
[context](contexts.md).

## defer

`defer` runs a block at the end of the `go` or of the `async def`, even after an error. The last one runs first:

```ruby
class Kitchen
  include Ract::Async

  def cook
    go do
      defer { puts 'turn off the light' }
      defer { puts 'wash the pan' }

      puts 'cook'
    end
  end
end

Kitchen.new.cook.value
```

```text
cook
wash the pan
turn off the light
```

Write the `defer` right after you take something, so nobody forgets to give it back:

```ruby
go do
  folder = Dir.mktmpdir
  defer { FileUtils.rm_rf(folder) }

  convert(folder)
end
```

It works only inside a task. In a plain method, use `ensure`.

## The errors of Ract

All of them are a `Ract::Error`:

| Error | When |
|---|---|
| `Ract::TimeoutError` | `value` or `Ract.all` passed its `timeout:` |
| `Ract::Canceled` | someone canceled the [context](contexts.md) |
| `Ract::DeadlineExceeded` | the context passed its time. It is a `Ract::TimeoutError` too |
| `Ract::Closed` | a send to a closed chan, or a second `close` |
| `Ract::IsolationError` | something cannot be copied into a `go` block or into a chan |

Ruby itself raises `Ractor::IsolationError`, for a constant or a global variable that a `go` block cannot read.
