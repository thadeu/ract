---
title: Coming from Go
nav_order: 12
---

# Coming from Go

The words are the same, and most of the rules too.

| Go | Ract |
|---|---|
| `go f(x)` | `go { f(x) }` |
| `ch := make(chan int)` | `ch = Ract.make(:chan)` |
| `make(chan int, 100)` | `Ract.make(:chan, 100)` |
| `ch <- v` | `ch << v` |
| `v := <-ch` | `v = ch.take` |
| `v, ok := <-ch` | `v, ok = ch.receive` |
| `for v := range ch` | `ch.each { }` |
| `close(ch)`, `len(ch)`, `cap(ch)` | `ch.close`, `ch.len`, `ch.cap` |
| `var wg sync.WaitGroup` | `wg = Ract.make(:wait_group)` |
| `wg.Go(f)`, `Add`, `Done`, `Wait` | `wg.go { }`, `wg.add`, `wg.done`, `wg.wait` |
| `defer f()` | `defer { }` |
| `select` | `Ract.select` |
| `case <-time.After(d)` | `after: 5` |
| `context.Background()` | `Ract.context` |
| `context.WithCancel`, `WithTimeout`, `WithDeadline`, `WithValue` | `ctx.with`, with `timeout:`, `deadline:` or `values:` |
| `defer cancel()` | the end of the block of `with` |
| `cancel(cause)`, `context.Cause(ctx)`, `ctx.Err()` | `ctx.cancel(error)`, `ctx.cause`, `ctx.error` |
| `select` with `case <-ctx.Done()` | `ctx.take(ch)`, `ctx.put(ch, v)`, or `ctx.done` in a `Ract.select` |
| `context.AfterFunc`, `context.WithoutCancel` | `ctx.on_cancel { }`, `ctx.detach` |

## The same program

```go
jobs := make(chan int, 5)
squares := make(chan int, 5)
var wg sync.WaitGroup

for range 2 {
	wg.Go(func() {
		for n := range jobs {
			squares <- n * n
		}
	})
}

for n := range 5 {
	jobs <- n
}
close(jobs)

wg.Wait()
close(squares)

sum := 0
for n := range squares {
	sum += n
}
fmt.Println(sum)
```

```ruby
jobs    = Ract.make(:chan, 5)
squares = Ract.make(:chan, 5)
wg      = Ract.make(:wait_group)

2.times do
  wg.go do
    jobs.each { |n| squares << (n * n) }
  end
end

5.times { |n| jobs << n }
jobs.close

wg.wait
squares.close

puts squares.each.sum
```

```text
30
```

## What is different

- **A `go` gives a value.** It returns a task, so `task.value` and `Ract.all` often do the work of a chan.
- **An error does not end the program.** A panic in a goroutine does. In Ract, `value`, `Ract.all` and `wg.wait` raise the error.
- **Nothing is shared.** A goroutine can change your variables, and a `go` block gets a frozen copy. So there are no data races between
  `go` blocks, and a value sent through a chan is a copy too.
- **A `go` is heavier than a goroutine.** It costs about a tenth of a millisecond. Start as many as you have cores, not a hundred thousand.
- **A message is heavier too**, tens of microseconds. Send slices.
- **`defer` belongs to the task**, not to the method. It runs when the `go` or the `async def` ends.
- **There is no deadlock detector.** Go stops with "all goroutines are asleep". Here, the program waits.
- **A context comes first.** When a value and the end of the context are both ready, `select` in Go picks one at random. `ctx.take` always
  raises. [More about contexts](contexts.md).
- **To wait, there is another word.** Goroutines do both jobs. In Ruby, `go` is for work that computes, and
  [async def](async-def.md) for work that waits.
