---
title: Patterns
nav_order: 9
---

# Patterns

Common shapes, ready to copy. In each one, change the work and keep the rest.

| You want to | Use |
|---|---|
| Work on a long list with a few tasks | [A pool of workers](#a-pool-of-workers) |
| Start many tasks, but run a few | [A limit](#limit-how-many-run-together) |
| Read, change and save at the same time | [A pipeline](#a-pipeline) |
| Use the results in order, before the end | [Keep the order](#keep-the-order) |
| End a task from outside | [Stop a task](#stop-a-task) |

## A pool of workers

Four workers share one list of jobs. `each` ends when the chan is closed and empty:

```ruby
jobs    = Ract.make(:chan, 10)
results = Ract.make(:chan, 10)

workers = 4.times.map do
  Ract.go { jobs.each { |number| results << (number**2) } }
end

10.times { |number| jobs << number }
jobs.close

Ract.all(workers)
results.close

p results.each.sort
```

```text
[0, 1, 4, 9, 16, 25, 36, 49, 64, 81]
```

`results` has room for every value here. With less room, the workers wait for you to take, and `Ract.all(workers)` never ends.
Then take while they run, as in [this example](wait-groups.md#close-a-chan-when-everyone-is-done).

For work that computes, use as many workers as you have cores: `Etc.nprocessors`.

## Limit how many run together

A chan with two places is a limit of two. Each task takes a place, and `defer` gives it back, even after an error:

```ruby
class Backup
  include Ract::Async

  def initialize(names) = @names = names

  def run
    slots = Ract.make(:chan, 2)

    Ract.all(@names.map { |name| go { one(name, slots) } })
  end

  private

  def one(name, slots)
    slots << true
    defer { slots.take }

    name.upcase
  end
end

p Backup.new(['a', 'b', 'c']).run
```

```text
["A", "B", "C"]
```

This also works with `async def`, for example to send only five requests at a time.

## A pipeline

Each step works while the next one is busy. The small chans keep the memory low, because a fast step waits for a slow one:

```ruby
require 'json'

File.write('orders.jsonl', (1..100).map { |n| "#{JSON.generate(total: n)}\n" }.join)

lines  = Ract.make(:chan, 10)
orders = Ract.make(:chan, 10)

Ract.go do
  File.foreach('orders.jsonl').each_slice(10) { |slice| lines << slice }
ensure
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

p(orders.each.sum { |slice| slice.sum { |order| order['total'] } })
```

```text
5050
```

Each step closes its chan in an `ensure`, so an error in one step ends the next ones too. To raise that error here, call
`parsers.wait` once more at the end.

## Keep the order

Parallel workers end in any order. `Ract.all` puts the values back in order, but only at the end. To use them in order while the
others run, give each result a chan of its own:

```ruby
pages = ['one', 'two', 'three'].map do |text|
  page = Ract.make(:chan, 1)

  Ract.go do
    page << text.upcase
  ensure
    page.close
  end

  page
end

pages.each { |page| puts page.take }
```

```text
ONE
TWO
THREE
```

## Stop a task

Nothing stops a task by force. The task has to ask. A [context](contexts.md) does it for you, also with a time limit:

```ruby
numbers = Ract.make(:chan)

Ract.context do |ctx|
  Ract.go { 1.step { |number| ctx.put(numbers, number) } }

  p Array.new(3) { numbers.take }
end
```

```text
[1, 2, 3]
```

When the task has something to say at the end, use a chan. A closed one is always ready, so closing it tells every task that looks at it:

```ruby
numbers = Ract.make(:chan)
stop    = Ract.make(:chan)

producer = Ract.go do
  number = 0

  loop do
    case Ract.select(stop, [numbers, number])
    in [^stop, _]        then break "stopped at #{number}"
    in [^numbers, :sent] then number += 1
    end
  end
end

p Array.new(3) { numbers.take }

stop.close
puts producer.value
```

```text
[0, 1, 2]
stopped at 3
```

In a loop that only computes, look at `stop` now and then, without waiting: `Ract.select(stop, default: true) != :default`.
