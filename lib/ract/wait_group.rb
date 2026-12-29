# frozen_string_literal: true

module Ract
  # Waits for many tasks, without their values.
  class WaitGroup
    def initialize
      @broker = Broker.current
      @id = Broker.ask(@broker, :make_group)

      ObjectSpace.define_finalizer(self, Broker.release(@broker, @id))
      freeze
    end

    # Runs the block in parallel, as Ract.go does, and counts it.
    def go(&block)
      work = Isolate.call(block)
      add

      begin
        Ract.spawn(self, work) { |group, job| group.settle(job) }
      rescue StandardError
        done
        raise
      end
    end

    def add(amount = 1)
      raise ArgumentError, "add: expected an Integer, got #{amount.class}" unless amount.is_a?(Integer)

      raise Error, 'negative wait group counter' if Broker.ask(@broker, :add, @id, amount) == :negative

      self
    end

    def done = add(-1)

    # Waits for every task, then raises the first error, if any.
    def wait
      failure, = Broker.ask(@broker, :wait, @id)

      failure ? raise(failure) : self
    end

    def settle(work)
      Scope.settle(&work).tap { |status, result| report(result) if status == :error }
    ensure
      done
    end

    def inspect = "#<#{self.class} #{@id}>"

    private

    # An error that holds something that cannot be copied goes as its text.
    def report(error)
      Broker.ask(@broker, :fail, @id, error)
    rescue IsolationError
      plain = Error.new("#{error.class}: #{error.message}").tap { it.set_backtrace(error.backtrace) }

      Broker.ask(@broker, :fail, @id, plain)
    end
  end
end
