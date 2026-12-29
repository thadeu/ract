---
title: Wait groups
nav_order: 7
---

# Wait groups

A wait group waits for many tasks when you do not need their values:

```ruby
wg = Ract.make(:wait_group)

3.times do |number|
  wg.go { File.write("part-#{number}.txt", 'x' * number) }
end

wg.wait
p Dir['part-*.txt'].sort
```

```text
["part-0.txt", "part-1.txt", "part-2.txt"]
```

`wg.go` works as `Ract.go`, and counts the task. When you do need the values, `Ract.all` is shorter.

## When a task fails

The others finish, and then `wait` raises the first error:

```ruby
wg = Ract.make(:wait_group)

wg.go { raise ArgumentError, 'bad file' }
wg.go { File.write('good.txt', 'ok') }

begin
  wg.wait
rescue ArgumentError => e
  puts e.message, File.read('good.txt')
end
```

```text
bad file
ok
```

## Close a chan when everyone is done

Many tasks send, and one more waits for all of them and closes the chan. Then `each` knows when to end:

```ruby
wg    = Ract.make(:wait_group)
words = Ract.make(:chan, 10)

['a b a', 'b c'].each do |text|
  wg.go { words << text.split.tally }
end

Ract.go do
  wg.wait
ensure
  words.close
end

totals = words.each.reduce { |all, count| all.merge(count) { |_, a, b| a + b } }

p totals.sort
```

```text
[["a", 2], ["b", 2], ["c", 1]]
```

Keep the `ensure`: without it, a task that fails leaves the chan open, and `each` waits forever.

## Count by hand

`add` and `done` count work that `wg.go` did not start, such as an `async def`. Call `add` before the work starts, and `done` when
it ends, in a `defer`:

```ruby
class Mailer
  include Ract::Async

  def deliver_all(names)
    wg = Ract.make(:wait_group)

    names.each do |name|
      wg.add
      deliver(name, wg)
    end

    wg.wait
    puts 'all sent'
  end

  async def deliver(name, group)
    defer { group.done }

    sleep 0.01 # a request to send it to name
  end
end

Mailer.new.deliver_all(['ana', 'bia'])
```

```text
all sent
```

`add` accepts only an Integer, and the count cannot go below zero. An error in this work does not reach `wait`: only `wg.go` does that.

When `wg.go` cannot start its task, it raises and does not count it, so `wait` still ends.
