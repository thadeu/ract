# frozen_string_literal: true

module Ract
  # Tells many tasks to stop: at a time, or when someone calls cancel. What was made from it stops too.
  class Context
    # The chan that closes when the context ends. Only the context closes it.
    class Done < Chan
      # Keeps the parent in use: without it, a cancel from above would not arrive here.
      def initialize(parent)
        @parent = parent
        super()
      end

      def <<(_value) = raise(Error, 'done: only the context closes this chan')
      def close = raise(Error, 'done: call cancel on the context')
    end

    # How each context ended, as this Ractor knows it. The broker tells it once, so to ask again costs no message.
    class Outcomes
      def self.here = Ractor.store_if_absent(:ract_outcomes) { new }

      def initialize
        @lock = Mutex.new
        @known = ObjectSpace::WeakKeyMap.new
      end

      def of(context)
        @lock.synchronize do
          @known.clear unless @pid == Process.pid
          @pid = Process.pid

          found = @known[context] ||= yield
          found = hear(context, found) if found.is_a?(Ractor::Port)

          found unless found.is_a?(Ractor::Port)
        end
      end

      private

      # The broker says it only once, so an interrupt has to wait until we keep it. This never blocks.
      def hear(context, port)
        Thread.handle_interrupt(Object => :never) do
          @known[context] = port.receive(timeout: 0) || port
        end
      end
    end

    # What `on_cancel` returns.
    class Hook
      def initialize(done, work)
        @lock = Mutex.new
        @thread = Thread.new do
          done.receive

          Ract.background(&work).value if claim(:started)
        end
        @thread.report_on_exception = false
      end

      # Returns true if the block will not run. Does not wait for a block that already started.
      def stop = claim(:stopped).tap { |stopped| @thread.kill if stopped }

      # Waits for the end of the block.
      def wait
        @thread.join
        self
      end

      private

      def claim(state)
        @lock.synchronize { @state ? false : (@state = state) && true }
      end
    end

    private_constant :Outcomes, :Hook

    attr_reader :done

    class << self
      # @api private
      # With a block, cancels the context at the end of the block and returns its value.
      def open(parent = nil, **)
        context = new(parent, **)
        return context unless block_given?

        begin
          yield context
        ensure
          context.cancel
        end
      end

      private :new
    end

    def initialize(parent, timeout: nil, deadline: nil, cause: nil, values: {})
      raise ArgumentError, 'context: a cause needs a timeout or a deadline' if cause && !(timeout || deadline)

      expect_error(cause)
      limit = seconds(timeout, deadline)
      above = parent&.ends_at

      @values = Isolate.copy({ **parent&.values, **values }, 'the values')
      @done = Done.new(parent&.done)
      @ends_at = [above, limit && (now + limit)].compact.min

      # The parent ends this one too, so the broker needs a time only when ours comes first
      register(parent, *(@ends_at == above ? [nil, nil, nil] : [@ends_at, limit, cause]))
      freeze
    end

    # A new context that also stops when this one does. Takes the same options as Ract.context.
    def with(**, &) = Context.open(self, **, &)

    # A new context with the same values, that goes on when this one stops.
    def detach(values: {}, **, &) = Context.open(values: { **@values, **values }, **, &)

    # Stops it, and what was made from it. Only the first call counts.
    def cancel(cause = nil)
      expect_error(cause)
      Broker.report(@done.broker, :cancel_context, @done.id, cause)

      self
    end

    def canceled? = !outcome.nil?

    # Raises Ract::Canceled or Ract::DeadlineExceeded when the context ended. The `cause` of the error says why.
    def check
      reason, cause, limit = outcome
      return self unless reason
      raise Canceled, 'context canceled', cause: cause if reason == :canceled

      raise DeadlineExceeded, "context deadline exceeded after #{limit.to_f.round(3)}s", cause: cause
    end

    # The error that `check` raises, or nil.
    def error
      check
      nil
    rescue Canceled, DeadlineExceeded => e
      e
    end

    # Why it ended: what was given to cancel, or else the error.
    def cause = error&.then { it.cause || it }

    def deadline = @ends_at && (Time.now + remaining)

    # Seconds until the deadline, 0 when it passed, nil without one.
    def remaining = @ends_at && [@ends_at - now, 0].max

    def [](key) = @values[key]

    # Like chan.take, chan.receive and chan.each, and `put` for chan <<. These raise when the context ends.
    def take(chan) = receive(chan).first

    def receive(chan)
      check
      found = Ract.select(chan, @done)
      check if found.chan.equal?(@done)

      [found.value, found.ok]
    end

    def each(chan)
      return enum_for(:each, chan) unless block_given?

      while receive(chan) in [value, true]
        yield value
      end

      self
    end

    def put(chan, value)
      check
      check if Ract.select([chan, value], @done).chan.equal?(@done)

      self
    end

    def sleep(seconds)
      check
      check unless Ract.select(@done, after: seconds) == :timeout

      self
    end

    # Runs the block in the background when the context ends.
    def on_cancel(&block)
      raise ArgumentError, 'on_cancel: pass a block' unless block

      Hook.new(@done, block)
    end

    def inspect = "#<#{self.class} #{@done.id}>"

    protected

    attr_reader :ends_at, :values

    private

    def now = Broker::Contexts.now

    def register(parent, *timer)
      Broker.report(@done.broker, :make_context, @done.id, parent&.done&.id, *timer)
    end

    # Seconds until the end, or nil.
    def seconds(timeout, deadline)
      raise ArgumentError, 'context: use timeout or deadline, not both' if timeout && deadline
      return timeout && check_timeout(timeout) unless deadline
      raise ArgumentError, "context: the deadline must be a Time, got #{deadline.class}" unless deadline.is_a?(Time)

      deadline - Time.now
    end

    def check_timeout(timeout)
      unless timeout.is_a?(Numeric) && timeout.real? && !timeout.to_f.nan?
        raise ArgumentError, "context: the timeout must be a number of seconds, got #{timeout.inspect}"
      end

      # A Time cannot be infinite, and it never comes anyway
      timeout unless timeout.to_f.infinite? == 1
    end

    def expect_error(cause)
      return if cause.nil? || cause.is_a?(Exception)

      raise ArgumentError, "context: the cause must be an error, got #{cause.class}"
    end

    def outcome
      Outcomes.here.of(self) do
        port = Ractor::Port.new
        ended, = Broker.watch(@done.broker, port, @done.id)

        ended || port
      end
    end
  end
end
