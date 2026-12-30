---
title: How it works
nav_order: 13
---

# How it works

You do not need this page to use Ract. It helps to know why a rule exists, or what something costs.

## Why Ractors

In a Ruby process, only one thread runs Ruby code at a time. Threads are good to wait, but four of them still use one core to compute.
A Ractor has a lock of its own, so each one can use a core.

The price is that Ractors do not share objects, except the ones that are frozen all the way down. The block of a plain `Ractor.new` sees
nothing from outside, and you pass everything by hand. Ract does that part for you.

## What happens in a `go`

1. Ract asks Ruby to separate the block from the variables around it.
2. Ruby refuses the first variable that is not frozen. Ract makes a frozen copy of it and tries again, until all of them have one.
3. When the block uses `self`, the object gets a frozen copy too.
4. Your variables get their original values back, and the block starts in a new Ractor.
5. The value of the block goes to the task. An error does too, and `value` raises it.

This is why the block does not see what you change later, and why the size of what it reads matters.

## What happens in an `async def`

The method keeps its code under another name, and the name you call starts a Thread with it. There is no copy: a Thread sees everything.
In Rails, Ract also carries the `Current` attributes, the time zone and the locale into that Thread, and gives the database connection back.

## What happens in a chan

Each process has one more Ractor, the **broker**. It owns every chan and every wait group. A chan in your hands is only a number and the
address of the broker, so it can go into any task.

```text
task A  --  "send 7 to chan 3"  -->  broker  --  "7"  -->  task B
```

The broker answers one message at a time. This has three effects:

- A `select` over many chans takes from exactly one of them.
- Each message costs tens of microseconds, because it goes to the broker and back.
- All the chans of the process share the broker. Many small messages keep it busy, so send slices.

When something interrupts a `take`, the broker gets the value back and puts it at the front of the chan. The interrupted task can wait up
to one second for the broker to say if there was a value.

One bad message does not stop the broker. It answers with a `Ract::Error` to the task that asked, and the other chans go on.

## What happens in a context

A context is a chan too, its `done`, that nobody sends to. The broker closes it, and the ones made from it, on `cancel` or when the time
comes. The broker does not wait for that time: it is only how long it listens for the next message.

Each Ractor hears once from the broker how a context ended, and keeps it. So `ctx.check` in a loop sends no message.

## Fork

A fork copies the process, but not its other Ractors. The new process has no broker, so the chans of the parent do not work there, and
raise `Ract::Error`. Make new ones after the fork: the first `Ract.make` starts a new broker.

## Read the code

It is small. Good places to start:

- [`isolate.rb`](https://github.com/thadeu/ract/blob/main/lib/ract/isolate.rb): the frozen copies
- [`broker/server.rb`](https://github.com/thadeu/ract/blob/main/lib/ract/broker/server.rb): chans, wait groups and select
- [`async.rb`](https://github.com/thadeu/ract/blob/main/lib/ract/async.rb): `async def`
