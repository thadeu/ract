---
title: Getting started
nav_order: 2
---

# Getting started

## Install

Ract needs **Ruby 4.1 or newer**.

```bash
bundle add ract
```

To try it without an app, run `gem install ract` and start the script with `require 'ract'`.

## Your first `go`

`Ract.go` runs a block in parallel and returns a **task** at once. `value` waits for the task and gives its value:

```ruby
task = Ract.go { (1..1_000_000).sum }

puts 'this line does not wait'
puts task.value
```

```text
this line does not wait
500000500000
```

## Many at the same time

Start all of them, then ask for all the values. `Ract.all` gives them **in the order of the list**, whichever ends first:

```ruby
def prime?(number) = number > 1 && (2..Integer.sqrt(number)).none? { |n| (number % n).zero? }

ranges = [1..20_000, 20_001..40_000, 40_001..60_000]
tasks  = ranges.map { |range| Ract.go { range.count { |number| prime?(number) } } }

p Ract.all(tasks)
```

```text
[2262, 1941, 1854]
```

A common mistake is to ask for the value inside the `map`. Then each task waits for the one before, and nothing is parallel:

```ruby
ranges.map { |range| Ract.go { count(range) }.value } # one by one
```

## Your first `async def`

Inside a class, `include Ract::Async` gives you short words. `async def` makes a method that runs in the background:

```ruby
class Page
  include Ract::Async

  def load = Ract.all(title, comments)

  async def title
    sleep 0.1 # a request
    'Ract'
  end

  async def comments
    sleep 0.1 # a query
    ['nice', 'fast']
  end
end

p Page.new.load
```

```text
["Ract", ["nice", "fast"]]
```

The two methods wait at the same time, so the page takes 0.1 second and not 0.2.

## Which one do I use?

Ask what makes the work slow:

| The work | Use | Because |
|---|---|---|
| **computes**: parse, count, hash, resize | `go { }` | it runs in a Ractor, on its own core |
| **waits**: HTTP, database, a command | `async def` | it runs in a Thread, which is cheap and sees everything |
| is tiny, less than a millisecond | plain Ruby | starting a task costs more than the work |

`go` has one rule more: the block works on a **frozen copy** of what it reads. [This page](go.md#what-the-block-sees) shows what
that means.

## Three ways to have the words

| | You write | Who gets the words |
|---|---|---|
| Nothing to include | `Ract.go { }` | nobody |
| `include Ract::Async` | `go { }`, `async def`, `defer` | that class |
| `gem 'ract', require: 'ract/global'` | the same | every class of the app |

In a gem, use one of the first two. The third one changes `Object`, which is a decision of the app.

## Next

- [go](go.md) and [async def](async-def.md) in detail
- [Chans](chans.md), when tasks have to talk to each other
