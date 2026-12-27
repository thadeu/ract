# frozen_string_literal: true

module Ract
  # Passes values between tasks. A value sent is copied.
  class Chan
    attr_reader :cap, :broker, :id

    def initialize(size = 0)
      raise ArgumentError, 'chan: the size must be 0 or more' unless size.is_a?(Integer) && !size.negative?

      @cap = size
      @broker = Broker.current
      @id = Broker.ask(@broker, :make_chan, size)

      ObjectSpace.define_finalizer(self, Broker.release(@broker, @id))
      freeze
    end

    # Waits until there is room, or someone to take the value.
    def <<(value)
      _, closed, = Broker.select(@broker, [[:send, @id, value]])
      raise Closed, 'send on closed chan' if closed

      self
    end

    # Waits for the next value. Returns nil when the chan is closed and empty.
    def take = receive.first

    # Like take, but returns [value, ok]. Only a chan closed and empty has ok = false.
    def receive = Broker.select(@broker, [[:take, @id]]).drop(1)

    # Yields each value until the chan is closed and empty.
    def each
      return enum_for(:each) unless block_given?

      while receive in [value, true]
        yield value
      end

      self
    end

    def close
      raise Closed, 'close of closed chan' if Broker.ask(@broker, :close, @id) == :closed

      self
    end

    # How many values wait in the buffer.
    def len = Broker.ask(@broker, :size, @id)

    def inspect = "#<#{self.class} #{@id}>"
  end
end
