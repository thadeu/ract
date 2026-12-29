---
title: go
nav_order: 3
---

# go

`go` runs a block in a Ractor, in parallel with the rest of the program. Use it for work that **computes**.

```ruby
class Prices
  include Ract::Async

  def initialize(tax) = @tax = tax

  def total(prices)
    pieces = prices.each_slice(1_000).map { |piece| go { piece.sum { |price| with_tax(price) } } }

    Ract.all(pieces).sum
  end

  private

  def with_tax(price) = price * @tax
end

p Prices.new(2).total((1..5_000).to_a)
```

```text
25005000
```

`Ract.go { }` is the same without the `include`. `ract { }` is another name for `go { }`.

## What the block sees

The block reads local variables, `@variables` and methods, private ones too. It gets a **frozen copy** of them, made when you call `go`:

```ruby
names = ['ana']
task  = Ract.go { names.size }
names << 'bia'

p task.value, names.size
```

```text
1
2
```

Your own `names` is still free to change. The copy is not, so return a new value instead of changing one from outside:

```ruby
list = [3, 1, 2]

begin
  Ract.go { list.sort! }.value
rescue FrozenError => e
  puts e.class
end

p Ract.go { list.sort }.value
```

```text
FrozenError
[1, 2, 3]
```

| Inside `go` | What happens |
|---|---|
| Read a variable, call a method | works |
| Change something from outside | `FrozenError`: return the value |
| Use a file, a socket or a database record from outside | `Ract::IsolationError`: open it inside the block |
| Use a variable that is set again later | `Ract::IsolationError`: copy it first |
| Use a constant that is not frozen | `Ractor::IsolationError`: freeze it all the way down |
| Use the task of another `go` | `Ract::IsolationError`: use a [chan](chans.md) |
| Use ActiveRecord | does not work: use [async def](async-def.md) |

[Troubleshooting](troubleshooting.md) has the fix for each one, with code.

### Open files inside

Pass the path, not the file:

```ruby
File.write('notes.txt', "one\ntwo\n")
path = 'notes.txt'

p Ract.go { File.foreach(path).count }.value
```

```text
2
```

### The object is copied too

A block that uses a `@variable` or a method copies the **whole object**. A small class is cheap to copy. An object that holds
a big cache or a logger is slow, or cannot be copied at all. When that happens, put what the block needs in a local variable:

```ruby
class Import
  include Ract::Async

  def initialize(path)
    @path = path
    @log  = $stdout # cannot be copied
  end

  def size
    path = @path

    go { path.size }.value
  end
end

p Import.new('orders.csv').size
```

```text
10
```

## How big should the work be?

A `go` costs about a tenth of a millisecond, plus the copy of what it reads. Cut a long list into a few big pieces, as `Prices`
does above. One `go` for each item of a long list is slower than plain Ruby.

There is no limit on how many run at the same time. For hundreds of files, use [a pool of workers](patterns.md#a-pool-of-workers) or
[a limit](patterns.md#limit-how-many-run-together).

## The value comes back once, and stays

A task keeps its value, so you can ask as many times as you want. It is your own object, and it is not frozen:

```ruby
task = Ract.go { [1, 2] }
task.value << 3

p task.value
```

```text
[1, 2, 3]
```
