# frozen_string_literal: true

module Ract
  # One Ractor per process that owns every chan and wait group. It answers one
  # message at a time, so a select over many chans is atomic. This is the side that asks.
  module Broker
    LOCK = Mutex.new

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

        port.receive
      ensure
        port.close
      end

      # Waits for the first case that is ready. A case is [:take, id] or [:send, id, value].
      def select(broker, cases, after: nil, default: false)
        port = Ractor::Port.new
        post(broker, port, :select, cases, !default)

        answer = after ? port.receive(timeout: [after, 0].max) : port.receive
        answer ||= cancel(broker, port)
      ensure
        notify(broker, port, :cancel) unless answer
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

      def cancel(broker, port)
        post(broker, port, :cancel)
        port.receive
      end

      def post(broker, *message)
        broker.send(message)
      rescue Ractor::ClosedError
        raise Error, 'this chan or wait group was made before a fork. Make it in the new process'
      rescue Ractor::Error, TypeError => e
        raise IsolationError, "cannot send the value: #{e.message}"
      end
    end
  end
end
