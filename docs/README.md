---
title: Home
nav_order: 1
permalink: /
---

<p align="center">
  <img src="./assets/ract.png" alt="Ract" width="180">
</p>

# Ract

Go in Ruby: parallel blocks, background methods, chans, wait groups and select. No dependencies.

```ruby
tasks = [30, 31, 32].map do |n|
  Ract.go { (1..n).reduce(:*) }
end

p Ract.all(tasks).map { |number| number.digits.size }
```

```text
[33, 34, 36]
```

Each `go` block runs on its own core, reads your variables without passing them by hand, and gives its value or its error
back to you.

## Start here

1. [Getting started](getting-started.md): install it, and write your first parallel code in five minutes.
2. [go](go.md) and [async def](async-def.md): the two words that start work, and when to use each one.
3. [Errors, timeouts and defer](errors.md): what happens when the work fails.

## Make tasks talk

- [Chans](chans.md) carry values from one task to another.
- [Wait groups](wait-groups.md) wait for many tasks.
- [Select](select.md) waits for the first of many chans.
- [Contexts](contexts.md) tell many tasks to stop, at a time or by hand.
- [Patterns](patterns.md): a pool of workers, a limit, a pipeline and others, ready to copy.

## In your app

- [Rails](rails.md)
- [Sidekiq](sidekiq.md)

## Look it up

- [API](api.md): every method, on one page.
- [Troubleshooting](troubleshooting.md): each error message, and how to fix it.
- [Coming from Go](from-go.md): the same program in both languages.
- [How it works](how-it-works.md): what happens behind `go` and behind a chan.
- [Benchmarks](https://github.com/thadeu/ract#benchmarks), with the cases where Ract does not help.

## Are these examples right?

Yes, and the specs check it. When a page shows an output under an example, the example runs in CI and has to print exactly that.
