# frozen_string_literal: true

module Ract
  module Broker
    # The side that answers, inside the Ractor.
    class Server
      include Contexts

      Chan = Struct.new(:limit, :buffer, :takers, :senders, :closed)
      Group = Struct.new(:running, :failure, :waiters)
      Request = Struct.new(:port, :waiters)
      Waiter = Struct.new(:request, :index, :queue, :value)

      def initialize
        @items = {}
        @contexts = {}
        @timers = Contexts::Timers.new
        @requests = {}.compare_by_identity
        @last_id = 0
      end

      def run
        inbox = Ractor.current.default_port

        loop do
          message = inbox.receive(timeout: @timers.pause(Contexts.now))
          expire
          next unless message

          port, action, *args = message
          handle(port, action, args)
        end
      end

      private

      # Every chan of the process lives here, so one bad message must not take the others down.
      def handle(port, action, args)
        __send__(action, port, *args)
      rescue StandardError => e
        answer(port, Failure.new("#{e.class}: #{e.message}")) if port
      end

      def answer(port, message)
        port << message
        true
      rescue Ractor::ClosedError
        false
      end

      def store(port, item)
        @items[@last_id += 1] = item
        answer(port, @last_id)
      end

      def free(_port, id)
        context = @contexts.delete(id)
        leave(context) if context

        @items.delete(id)
      end

      def make_chan(port, limit) = store(port, Chan.new(limit, [], queue, queue, false))

      def make_group(port) = store(port, Group.new(0, nil, []))

      def queue = {}.compare_by_identity

      def size(port, id) = answer(port, @items[id].buffer.size)

      def close(port, id)
        chan = @items[id]
        return answer(port, :closed) if chan.closed

        shut(chan)
        answer(port, :ok)
      end

      def shut(chan)
        chan.closed = true
        finish(chan.takers, nil, false)
        finish(chan.senders, :closed, false)
      end

      def finish(waiters, value, open)
        while (waiter = waiters.first&.first)
          complete(waiter, value, open)
        end
      end

      def select(port, cases, wait)
        order = cases.each_with_index.to_a.shuffle

        order.each do |(action, id, value), index|
          result = action == :take ? take(@items[id]) : push(@items[id], value)
          next unless result

          delivered = answer(port, [index, *result])
          give_back(nil, id, result.first) if !delivered && action == :take && result.last
          return delivered
        end

        wait ? enqueue(port, cases) : answer(port, :default)
      end

      def enqueue(port, cases)
        request = @requests[port] = Request.new(port, [])

        cases.each_with_index do |(action, id, value), index|
          queue = action == :take ? @items[id].takers : @items[id].senders
          waiter = Waiter.new(request, index, queue, value)

          queue[waiter] = true
          request.waiters << waiter
        end
      end

      def cancel(port)
        request = @requests[port]
        return answer(port, :gone) unless request

        forget(request)
        answer(port, :timeout)
      end

      def take(chan)
        return [chan.buffer.shift.tap { refill(chan) }, true] unless chan.buffer.empty?

        sender = accept(chan)
        return [sender.value, true] if sender

        [nil, false] if chan.closed
      end

      # It was the oldest value, so it goes first. The buffer can be over its limit until the next take.
      def give_back(_port, id, value)
        chan = @items[id]

        chan.buffer.unshift(value) unless deliver(chan, value)
      end

      def push(chan, value)
        return [:closed, false] if chan.closed
        return [nil, true] if deliver(chan, value)

        [nil, true] if chan.buffer.size < chan.limit && chan.buffer.push(value)
      end

      def refill(chan)
        sender = accept(chan)

        chan.buffer << sender.value if sender
      end

      # Tells the next sender that its value was taken.
      def accept(chan)
        while (sender = chan.senders.first&.first)
          return sender if complete(sender, nil, true)
        end
      end

      # Gives the value to the next one that waits for it.
      def deliver(chan, value)
        while (taker = chan.takers.first&.first)
          return true if complete(taker, value, true)
        end
      end

      def complete(waiter, value, open)
        forget(waiter.request)
        answer(waiter.request.port, [waiter.index, value, open])
      end

      def forget(request)
        @requests.delete(request.port)
        request.waiters.each { |waiter| waiter.queue.delete(waiter) }
      end

      def add(port, id, amount)
        group = @items[id]
        return answer(port, :negative) if (group.running + amount).negative?

        group.running += amount
        wake(group)
        answer(port, :ok)
      end

      def fail(port, id, error)
        @items[id].failure ||= error
        answer(port, :ok)
      end

      def wait(port, id)
        @items[id].waiters << port
        wake(@items[id])
      end

      def wake(group)
        return unless group.running.zero?

        group.waiters.each { |port| answer(port, [group.failure]) }
        group.waiters.clear
      end
    end
  end
end
