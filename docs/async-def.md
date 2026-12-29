---
title: async def
nav_order: 4
---

# async def

`async def` makes a method that runs in the background, in a Thread. Use it for work that **waits**: HTTP, a database, a command.

```ruby
class Shipping
  include Ract::Async

  TIMES = { 'correios' => 0.03, 'jadlog' => 0.02, 'loggi' => 0.01 }.freeze

  def quotes = Ract.all(TIMES.keys.map { |carrier| quote(carrier) })

  async def quote(carrier)
    sleep TIMES[carrier] # a request
    "#{carrier}: ok"
  end
end

puts Shipping.new.quotes
```

```text
correios: ok
jadlog: ok
loggi: ok
```

Three requests take the time of the slowest one, and the answers are in the order of the calls.

## The call gives a task

The method starts when you call it. What you get is a task and not the value, so call `value`:

```ruby
class Greeting
  include Ract::Async

  async def hello(name) = "hello #{name}"
end

p Greeting.new.hello('ana')
p Greeting.new.hello('ana').value
```

```text
#<Ract::Task async>
"hello ana"
```

## Next to `go`

| | `go` | `async def` |
|---|---|---|
| Runs in | a Ractor | a Thread |
| Uses more cores for Ruby code | yes | no |
| Sees | a frozen copy | the object itself |
| ActiveRecord, sockets, any gem | mostly no | yes |

An `async def` sees the object itself, so it can change it. Then the rules of threads apply: when two tasks change the same thing,
use a `Mutex`, or return the values and join them at the end.

## Where it works

- With `private` and `protected`, and with `async def self.name`.
- In a module that other classes include.
- In a subclass. There, `super` returns a task.
- Not with operators or setters, such as `async def name=(value)`.
- Not for `perform` in a job: the job would finish before the work. Write a plain `def`, and use `go` or `async def` inside it.

Each call starts a thread. For thousands of calls, [limit how many run together](patterns.md#limit-how-many-run-together).
