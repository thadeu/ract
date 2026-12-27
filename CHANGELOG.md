# Changelog

## 1.0.0 (2026-12-27)

A new gem, made to write Ruby as simply as Go. Nothing of 0.3 was kept, except `async def` and `Ract.all`/`Ract.take`.

- Needs Ruby 4.1.
- `go { }` runs in parallel, in a Ractor, with a frozen copy of what the block reads. `ract { }` is the same word.
- `async def` runs the method in the background as soon as it is called, and returns a task. There is no `_async` suffix.
- `Ract.all(tasks, timeout: 5)`, `task.value(timeout: 5)`.
- `Ract.make(:chan)`, `Ract.make(:wait_group)`, `Ract.select` and `defer`.
- An error of a task goes to stderr, as with a Ruby thread, and `value` raises it.
- `include Ract::Async` in each class that uses it, or `require 'ract/global'` for every class. Without it, the gem adds nothing to `Object`.
- Rails: `async def` keeps `Current`, the time zone and the locale, and gives the connection back.
- Removed: `Ract { }`, `Ract.new`, `then`, `rescue`, `catch`, `await`, `Ract.all_settled`, `Ract.resolve`, `Ract.reject` and `Ract.configure`.
