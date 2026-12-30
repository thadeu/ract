---
title: Troubleshooting
nav_order: 14
---

# Troubleshooting

Look for the message that you see.

## "`count` changes after it is set. Copy it first"

`Ract::IsolationError`. The block reads a variable that gets a new value somewhere, so Ruby cannot know which one you want.
Give the value a name of its own:

```ruby
count = 0
count += 1

value = count
p Ract.go { value * 10 }.value
```

```text
10
```

## "cannot copy `file` into the block"

`Ract::IsolationError`. Files, sockets, database records and tasks cannot be copied. Pass a path or an id, and open it inside the block:

```ruby
File.write('a.txt', 'hello')
path = 'a.txt'

p Ract.go { File.read(path) }.value
```

```text
"hello"
```

## "cannot copy self (Report) into the block"

The block uses a `@variable` or a method, so the whole object has to be copied, and something in it cannot be. Put what the block needs
in a local variable, as [here](go.md#the-object-is-copied-too), or move the work to a small class.

## "can not access non-shareable objects in constant"

`Ractor::IsolationError`. The constant can still change. Freeze it all the way down:

```ruby
COLORS = Ractor.make_shareable(['red', 'blue'])

p Ract.go { COLORS.size }.value
```

```text
2
```

For a list of strings, `# frozen_string_literal: true` at the top of the file and a `.freeze` on the list are enough.

## "can not access global variable"

`Ractor::IsolationError`. A `go` block cannot read your global variables. Read it before:

```ruby
$rate = 3
rate  = $rate

p Ract.go { rate * 2 }.value
```

```text
6
```

## "can't modify frozen Array"

`FrozenError`. The block changes something from outside, and it has a frozen copy. Return a new value, or change a `dup`:

```ruby
list = [1]

p Ract.go { list.dup << 2 }.value
```

```text
[1, 2]
```

## "this chan or wait group was made before a fork"

`Ract::Error`. Puma workers and Spring fork the process. Make the chan where you use it, not in an initializer or in a constant.

## "start Ract in the main Ractor first"

`Ract::Error`. You called `Ract.make` inside a plain `Ractor.new`, before anything else used Ract. Call `Ract.make` or `Ract.go` in the main
program first, or use `go` instead of `Ractor.new`.

## "add: expected an Integer"

`ArgumentError`. `wg.add` got something like `'1'` or `nil`. Convert it first, or use `wg.go`, which counts for you.

## "context canceled" or "context deadline exceeded after 5s"

`Ract::Canceled` or `Ract::DeadlineExceeded`. The work used a [context](contexts.md) that ended. The `cause` of the error says why, if someone
gave a reason. A context made with a block also ends with the block, so a task that uses it later gets `Ract::Canceled`.

## "done: only the context closes this chan"

`Ract::Error`. `ctx.done` is only to wait for. To end the context, call `ctx.cancel`. A select that sends to it raises `ArgumentError`.

## "context: the timeout must be a number of seconds"

`ArgumentError`. `timeout:` takes seconds, `deadline:` takes a `Time`, and only one of them. `cause:` takes an error, such as
`IOError.new('slow')`, and needs one of the two.

## "the broker failed" or "the broker of Ract has stopped"

`Ract::Error`. The part of Ract that owns the chans could not do what it was asked, or is gone. Your code should not be able to cause this,
so please [open an issue](https://github.com/thadeu/ract/issues) with the whole message.

In 1.0.0, a bad call such as `wg.add('1')` stopped every chan of the process, with a message about a fork that never happened. Update to
1.0.1 or newer.

## "defer: use it inside go or async def"

`Ract::Error`. A plain method has no task that ends. Use `ensure` there.

## The program never ends

Someone waits for a chan. Check these, in this order:

1. **Nobody closes the chan**, and `each` waits for more values. Close it in an `ensure`, on the side that sends.
2. **The chan is full, and nobody takes.** `Ract.all(workers)` waits for workers that wait for room. Take while they run, or make more room.
3. **A chan without a size is used in only one task.** Its `<<` waits for a `take` that comes later in the same code.

## The work is not faster

1. **`value` inside the `map`.** Each task then waits for the one before. Start all of them first, then call `Ract.all`.
2. **The pieces are too small.** Below a millisecond, the start costs more than the work.
3. **The slow part waits**, such as SQL or HTTP. `go` does not make it faster. Use `async def` to wait for many at the same time.
4. **The copy is big.** Give each block only its own piece, or the path of a file that it reads itself.

## The results are lost

The program ended before the tasks. Wait for them with `Ract.all`, `task.value` or `wg.wait`.

## A gem does not work inside `go`

Some gems with C code do not run in a Ractor, and others keep state that a Ractor cannot read. Use `async def` for them.

## Something else?

[Open an issue](https://github.com/thadeu/ract/issues) with the code, the message and the output of `ruby -v`.
