---
title: API
nav_order: 15
---

# API

## Ract

| Method | Does |
|---|---|
| `Ract.go { }` | runs the block in a Ractor, and returns a [task](#task) |
| `Ract.all(*tasks, timeout: nil)` | waits for the tasks, and returns their values in order. Accepts a list too. Raises the first error |
| `Ract.take(*tasks, timeout: nil)` | the same method as `Ract.all` |
| `Ract.make(:chan, size = 0)` | makes a [chan](#chan) |
| `Ract.make(:wait_group)` | makes a [wait group](#wait-group) |
| `Ract.context(timeout: nil, deadline: nil, cause: nil, values: {})` | makes a [context](#context) |
| `Ract.select(*cases, after: nil, default: false)` | waits for the first case. See [select](#select) |

## Context

`Ract.context` and `ctx.with` take these options. With a block, they cancel the context at its end, and return the value of the block.

| Option | Does |
|---|---|
| `timeout:` | ends it after some seconds |
| `deadline:` | ends it at a `Time`. Use one of the two |
| `cause:` | the error that says why, when the time ended it |
| `values:` | a Hash that `ctx[:key]` reads |

| Method | Does |
|---|---|
| `with(...)` | makes a context that ends with this one, or before |
| `detach(...)` | makes one with the same values, that goes on when this one ends |
| `cancel(cause = nil)` | ends it, and all that was made from it. Only the first call counts |
| `check` | raises `Ract::Canceled` or `Ract::DeadlineExceeded` when it ended |
| `canceled?` | `true` when it ended, for any reason |
| `error` | the error that `check` raises, or `nil` |
| `cause` | why it ended: what `cancel` or `cause:` got, or else the error |
| `take(ch)`, `receive(ch)`, `each(ch) { }`, `put(ch, value)`, `sleep(seconds)` | wait, and raise when it ends |
| `done` | a [chan](#chan) that closes when it ends, for a select |
| `deadline`, `remaining` | when it ends, and how many seconds are left. `nil` without a limit |
| `ctx[:key]` | one of its values, or `nil` |
| `on_cancel { }` | runs the block in the background when it ends. Returns a hook |
| `hook.stop` | `true` if the block will not run anymore |
| `hook.wait` | waits for the end of the block |

## Ract::Async

`include Ract::Async` gives a class these private words. `require 'ract/global'` gives them to every class.

| Word | Does |
|---|---|
| `go { }`, `ract { }` | the same as `Ract.go` |
| `async def name` | makes the method run in a Thread, and return a [task](#task) |
| `defer { }` | runs the block at the end of the task. The last one runs first |

## Task

What `go` and an `async def` return.

| Method | Does |
|---|---|
| `value(timeout: nil)` | waits, and returns the value or raises the error. After the timeout, raises `Ract::TimeoutError` |

## Chan

| Method | Does |
|---|---|
| `ch << value` | sends a copy. Waits for room, or for someone to take it. Raises `Ract::Closed` on a closed chan |
| `take` | waits for a value. `nil` when the chan is closed and empty |
| `receive` | the same, as `[value, ok]`. `ok` is `false` only when the chan is closed and empty |
| `each { }` | yields each value until the chan is closed and empty. Without a block, returns an Enumerator |
| `close` | no more sends. The values inside can still be taken. A second `close` raises `Ract::Closed` |
| `len` | how many values wait inside |
| `cap` | the size it was made with |

## Wait group

| Method | Does |
|---|---|
| `go { }` | runs the block as `Ract.go` does, counts it, and returns its task |
| `add(amount = 1)` | counts work that you start yourself. Only an Integer, or it raises `ArgumentError` |
| `done` | takes one from the count |
| `wait` | waits until the count is zero, then raises the first error of the `go` blocks, if any |

## Select

Without a block, each case is a chan, to take from, or `[chan, value]`, to send. It returns:

| Answer | When |
|---|---|
| `[chan, value]`, or `{ chan:, value:, ok: }` | a chan was ready. For a send, the value is `:sent` |
| `:timeout` | `after:` passed, in seconds |
| `:default` | nothing was ready, and `default:` is `true` |

With a block, it yields an object with these methods, runs the block of the case that is ready, and returns its value:

| Method | Does |
|---|---|
| `on.take(chan) { }` | takes. The block gets the value and, if it asks, `ok` |
| `on.put(chan, value) { }` | sends. New in 1.0.1: before, it was `on.send`, which still works |
| `on.after(seconds) { }` | runs when the time passes |
| `on.default { }` | runs when nothing is ready |

A send to a closed chan raises `Ract::Closed`.

## Errors

| Error | Parent |
|---|---|
| `Ract::Error` | `StandardError` |
| `Ract::Closed` | `Ract::Error` |
| `Ract::IsolationError` | `Ract::Error` |
| `Ract::TimeoutError` | `Ract::Error` |
| `Ract::Canceled` | `Ract::Error` |
| `Ract::DeadlineExceeded` | `Ract::TimeoutError` |

[When each one happens](errors.md#the-errors-of-ract).
