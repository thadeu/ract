<p align="center">
  <img src="./images/ract-no-bg.png" alt="Ract" width="400">
</p>

# Ract

Go in Ruby: parallel blocks, background methods, chans, wait groups and select. No dependencies.

[![CI](https://github.com/thadeu/ract/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/thadeu/ract/actions/workflows/ci.yml)
[![Gem Version](https://badge.fury.io/rb/ract.svg)](https://badge.fury.io/rb/ract)

```ruby
class SalesReport
  include Ract

  def initialize(folder) = @folder = folder

  def by_month
    Ract.all((1..12).map { |month| go { total(month) } })
  end

  def total(month)
    File.foreach("#{@folder}/#{month}.csv").sum do |line|
      _, quantity, price = line.split(',')
      quantity.to_i * price.to_f
    end
  end
end
```

Twelve files, one per core at the same time, and the totals come back in order.

## Install

Ract needs **Ruby 4.1 or newer**.

```bash
bundle add ract
```

## Two words to start

| | Runs in | Use it to |
|---|---|---|
| `go { }`, or `ract { }` | a Ractor, in parallel | **compute**: parse, count, hash, resize |
| `async def` | a Thread, in the background | **wait**: HTTP, database, files |

Both start at once and return a task. `task.value` waits for it and returns the value, or raises the original error.
`Ract.all` does it for many tasks, in order. `Ract.take` is the same method.

```ruby
class Shipping
  include Ract

  CARRIERS = %w[correios jadlog loggi].freeze

  def initialize(zip) = @zip = zip

  def cheapest
    quotes = Ract.all(CARRIERS.map { |carrier| quote(carrier) })

    quotes.min_by { |quote| quote['price'] }
  end

  async def quote(carrier)
    JSON.parse(Net::HTTP.get(URI("https://#{carrier}.example/quote?zip=#{@zip}")))
  end
end
```

- `Ract.all(tasks, timeout: 5)` and `task.value(timeout: 5)` raise `Ract::TimeoutError`. The work itself goes on.
- An error of a task goes to stderr at once, as with a Ruby thread, and `value` raises it. `Thread.report_on_exception = false`
  turns the message off.
- `async def` works with `private`, with `def self.` and with blocks. Inside a subclass, `super` returns a task.
- Each `async def` call starts a thread. For thousands of calls, [limit how many run together](#limit-how-many-run-together).

## What a `go` block sees

The block reads local variables, `@variables` and methods, without passing anything by hand. It gets a **frozen copy** of them.

| Inside `go` | What happens |
|---|---|
| Read a `@variable`, a local variable or call a method | works |
| Change a `@variable` or a list from outside | `FrozenError`: return the value instead |
| Use an object that holds a file, a socket or a database record | `Ract::IsolationError`, which names the variable |
| Use a variable that changes after it is set (`n += 1`) | `Ract::IsolationError`: copy it first, `value = n` |
| Use a constant that is not frozen all the way down | `Ractor::IsolationError`: freeze it. For strings, `# frozen_string_literal: true` is enough |
| Use ActiveRecord | does not work: use `async def` |

The whole object is copied when the block uses a `@variable` or a method of it. Use `go` in small classes.

## Go and Ract

| Go | Ract |
|---|---|
| `go f(x)` | `go { f(x) }` |
| `ch := make(chan int)` | `ch = Ract.make(:chan)` |
| `make(chan int, 100)` | `Ract.make(:chan, 100)` |
| `ch <- v` | `ch << v` |
| `v := <-ch` | `v = ch.take` |
| `v, ok := <-ch` | `v, ok = ch.receive` |
| `for v := range ch` | `ch.each { \|v\| ... }` |
| `close(ch)`, `len(ch)`, `cap(ch)` | `ch.close`, `ch.len`, `ch.cap` |
| `var wg sync.WaitGroup` | `wg = Ract.make(:wait_group)` |
| `wg.Go(f)`, `Add`, `Done`, `Wait` | `wg.go { ... }`, `wg.add`, `wg.done`, `wg.wait` |
| `defer f()` | `defer { ... }` |
| `select` | `Ract.select` |

## Chans

```ruby
jobs    = Ract.make(:chan, 100)
results = Ract.make(:chan, 100)

workers = 4.times.map do
  Ract.go { jobs.each { |job| results << (job * 2) } }
end

10.times { |job| jobs << job }
jobs.close

Ract.all(workers)
results.close

results.each { |result| puts result }
```

As in Go, a send waits until there is room or someone to take the value, and a send to a closed chan raises
`Ract::Closed`. A value sent is copied.

## Wait groups

```ruby
wg = Ract.make(:wait_group)

files.each do |file|
  wg.go { Thumbnail.call(file) }
end

wg.wait
```

When one fails, the others finish, and then `wait` raises the first error.

### Limit how many run together

```ruby
slots = Ract.make(:chan, 2)

files.each do |file|
  wg.go do
    slots << true
    defer { slots.take }

    process(file)
  end
end
```

`defer` runs at the end of the `go` or of the `async def`, even after an error, the last one first.

## Select

With pattern matching:

```ruby
case Ract.select(jobs, done, after: 5)
in [^jobs, { type: :email, to: }] then deliver(to)
in [^jobs, job]                   then run(job)
in [^done, _]                     then return
in :timeout                       then puts 'too slow'
end
```

`^jobs` means "it came from this chan". For a `@variable`, write `^@jobs`. For a method, `^(jobs)`.

Or with blocks:

```ruby
Ract.select do |on|
  on.take(jobs)   { |job| run(job) }
  on.send(out, 7) { puts 'sent' }
  on.after(5)     { puts 'too slow' }
end
```

| | `case/in` | block |
|---|---|---|
| Send | `Ract.select([out, 7])`, `in [^out, :sent]` | `on.send(out, 7) { ... }` |
| Do not wait | `default: true`, `in :default` | `on.default { ... }` |
| Closed chan | `in { chan: ^jobs, ok: false }` | `on.take(jobs) { \|job, ok\| ... }` |

## Rails

```ruby
class CustomerPage
  include Ract

  def initialize(customer) = @customer = customer

  def load
    orders, credit, tickets = Ract.all(recent_orders, credit_score, open_tickets)

    { orders:, credit:, tickets: }
  end

  private

  async def recent_orders = @customer.orders.order(id: :desc).limit(5).to_a
  async def credit_score  = Bureau.score(@customer.document)
  async def open_tickets  = Helpdesk.open(@customer.email)
end
```

Each `async def` keeps the `Current` attributes, the time zone and the locale of the caller, and gives its database
connection back at the end. Each one that uses the database needs a connection: keep the pool larger than your Puma threads.

### Live views

`go` blocks compute, a chan carries the updates, and one `async def` talks to Action Cable:

```ruby
class Import
  include Ract

  def initialize(id) = @id = id

  def run(files)
    counts = Ract.make(:chan, 100)
    screen = show(counts, files.size)

    Ract.all(files.map { |file| go { counts << Lines.count(file) } })
    counts.close
    screen.value
  end

  async def show(counts, total)
    done = 0

    counts.each do
      done += 1
      next if counts.len.positive?

      ActionCable.server.broadcast("import_#{@id}", { done:, total: })
    end
  end
end
```

The `next` skips the updates that already have a newer one waiting, so the browser gets only the latest. A broadcast from
inside `go` does not work, and a chan lives in one process: the cable is what reaches the others.

## Sidekiq

```ruby
class SalesJob
  include Sidekiq::Job
  include Ract

  def perform(folder)
    totals = Ract.all((1..12).map { |month| go { total("#{folder}/#{month}.csv") } })

    Report.insert_all(totals.map.with_index(1) { |total, month| { month:, total: } })
  end
end
```

An error in a `go` reaches `perform`, so Sidekiq retries as usual. `async def perform` is refused: the job would finish
before the work.

## Good to know

- A message through a chan costs tens of microseconds, and a `go` about a hundred. Use them for work of a millisecond or more.
- Work still running when the program ends is lost. Wait for it with `Ract.all` or `wg.wait`.
- Some gems with C code do not run in a Ractor, or stop every Ractor while they work. Use `async def` for them, or another process.
- After a `fork`, make new chans. The ones of the parent raise `Ract::Error`.

## Release

Change `lib/ract/version.rb` and commit to `main` with a `tag(...)` subject:

```
tag(patch): fix the select timeout
tag(minor): add contexts
tag(1.0.0): first stable release
```

Once CI is green, the version is tagged and a GitHub release is published with the gem.
