# frozen_string_literal: true

module Ract
  # One Ractor per process that owns every chan and wait group. It answers one
  # message at a time, so a select over many chans is atomic. This is the side that asks.
  module Broker
    LOCK = Mutex.new

    # What the broker answers when it could not do what it was asked.
    Failure = Data.define(:message)

    class << self
      def current
        return @ractor if @pid == Process.pid
        raise Error, 'start Ract in the main Ractor first: call Ract.make or go there' unless Ractor.main?

        LOCK.synchronize { start unless @pid == Process.pid }
        @ractor
      end

      # Sends one message and waits for its answer.
      def ask(broker, *)
        port = Ractor::Port.new
        post(broker, port, *)

        check(port.receive)
      ensure
        port.close
      end

      # Like ask, for a message that ends with an error. One that cannot be copied goes as its text.
      def report(broker, *, error)
        ask(broker, *, error)
      rescue IsolationError
        raise unless error

        plain = Error.new("#{error.class}: #{error.message}").tap { it.set_backtrace(error.backtrace) }
        ask(broker, *, plain)
      end

      # Like ask, but the port stays open: the broker sends one more message when the context ends.
      def watch(broker, port, id)
        post(broker, port, :watch, id)

        check(port.receive)
      end

      # Waits for the first case that is ready. A case is [:take, id] or [:send, id, value].
      def select(broker, cases, after: nil, default: false)
        port = Ractor::Port.new
        post(broker, port, :select, cases, !default)

        answer = after ? port.receive(timeout: [after, 0].max) : port.receive
        answer ||= cancel(broker, port)
        finished = true

        check(answer)
      ensure
        abandon(broker, port, cases, answer) unless finished
        port.close
      end

      # Frees a chan or a wait group that nobody uses anymore.
      def release(broker, id)
        proc { notify(broker, nil, :free, id) }
      end

      private

      # Sends a message that has no answer, to a broker that may be gone.
      def notify(broker, *message)
        broker.send(message)
      rescue Ractor::ClosedError
        nil
      end

      def start
        @ractor = Ractor.new(name: 'ract') { Server.new.run }
        @pid = Process.pid
      end

      def check(answer)
        raise Error, "the broker failed: #{answer.message}" if answer.is_a?(Failure)

        answer
      end

      # A Timeout or a Thread#kill can interrupt us when the broker has already given us a value.
      # Nobody is going to see that value anymore, so it goes back where it came from.
      def abandon(broker, port, cases, answer)
        # The broker does not outlive the process, so do not wait for it forever
        answer ||= port.receive(timeout: 1) if notify(broker, port, :cancel)
        return unless answer in [Integer => index, value, true]

        action, id = cases[index]
        notify(broker, nil, :give_back, id, value) if action == :take
      end

      def cancel(broker, port)
        post(broker, port, :cancel)
        port.receive
      end

      def post(broker, *message)
        broker.send(message)
      rescue Ractor::ClosedError
        raise Error, 'the broker of Ract has stopped' if broker.equal?(@ractor) && @pid == Process.pid

        raise Error, 'this chan or wait group was made before a fork. Make it in the new process'
      rescue Ractor::Error, TypeError => e
        raise IsolationError, "cannot send the value: #{e.message}"
      end
    end
  end
end
