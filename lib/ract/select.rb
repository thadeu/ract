# frozen_string_literal: true

module Ract
  # The case that a select chose. Reads as [chan, value] or {chan:, value:, ok:} in a case/in.
  Selected = Data.define(:chan, :value, :ok) do
    def deconstruct = [chan, value]
  end

  # Waits for the first of many chans.
  class Select
    # Each item is a chan to take from, or [chan, value] to send.
    def self.match(items, after: nil, default: false)
      select = new
      items.each { |chan, *value| value.empty? ? select.take(chan) : select.put(chan, *value) }

      select.after(after) if after
      select.default if default
      select.pick
    end

    def initialize
      @chans = []
      @cases = []
      @blocks = []
      @others = {}
      @options = {}
    end

    def take(chan, &) = add(chan, [:take], &)

    def put(chan, value, &)
      raise ArgumentError, 'select: only the context closes its done chan' if chan.is_a?(Context::Done)

      add(chan, [:send, value], &)
    end
    alias send put

    def after(seconds, &block)
      @options[:after] = seconds
      @others[:timeout] = block
    end

    def default(&block)
      @options[:default] = true
      @others[:default] = block
    end

    # Runs the block of the case that is ready and returns its value.
    def run
      index, value, ok = choose
      return @others[index]&.call if index.is_a?(Symbol)

      block = @blocks[index]
      return block&.call if @cases[index].first == :send

      strict = block&.lambda? && block.arity != 2

      strict ? block.call(value) : block&.call(value, ok)
    end

    # Returns the case that is ready.
    def pick
      index, value, ok = choose
      return index if index.is_a?(Symbol)

      Selected.new(@chans[index], @cases[index].first == :send ? :sent : value, ok)
    end

    private

    def add(chan, action, &block)
      raise ArgumentError, "select: expected a chan, got #{chan.class}" unless chan.is_a?(Chan)

      name, *value = action

      @chans << chan
      @cases << [name, chan.id, *value]
      @blocks << block
    end

    def choose
      raise ArgumentError, 'select: pass at least one chan' if @chans.empty?

      index, value, ok = Broker.select(@chans.first.broker, @cases, **@options)
      raise Closed, 'send on closed chan' if value == :closed && !ok

      [index, value, ok]
    end
  end
end
