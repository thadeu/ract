# frozen_string_literal: true

module Ract
  # Gives a `go` block a frozen copy of what it reads: local variables and self.
  module Isolate
    CAPTURED = /from variable '([^']+)'/
    REASSIGNED = /outer variable '([^']+)' may be reassigned/
    USES_SELF = /putself|instancevariable/

    class << self
      def call(block)
        code = block && RubyVM::InstructionSequence.of(block)
        raise ArgumentError, 'go: pass a block, as in go { work(10) }' unless code

        capture(block, owner(block, code))
      end

      def copy(value, label)
        Ractor.make_shareable(value, copy: true)
      rescue Ractor::Error, TypeError => e
        raise IsolationError, "go: cannot copy #{label} into the block: #{e.message}"
      end

      private

      def owner(block, code)
        receiver = block.binding.receiver

        return receiver if Ractor.shareable?(receiver)

        copy(receiver, "self (#{receiver.class})") if code.disasm.match?(USES_SELF)
      end

      # Ruby names one variable that it cannot share at a time, so each retry copies one more.
      def capture(block, owner)
        scope = block.binding
        copies = {}

        begin
          swap(scope, copies) { Ractor.shareable_proc(self: owner, &block) }
        rescue Ractor::IsolationError => e
          name = blocked_by(e, copies)
          copies[name] = copy(scope.local_variable_get(name), "`#{name}`")
          retry
        end
      end

      # Another thread that reads the variable now would get the frozen copy. A higher
      # priority gives this thread a longer turn, so none runs before the originals are back.
      def swap(scope, copies)
        originals = copies.to_h { |name, _| [name, scope.local_variable_get(name)] }
        priority = Thread.current.priority
        Thread.current.priority = 3
        copies.each { |name, value| scope.local_variable_set(name, value) }

        yield
      ensure
        originals.each { |name, value| scope.local_variable_set(name, value) }
        Thread.current.priority = priority
      end

      def blocked_by(error, copies)
        changes = error.message[REASSIGNED, 1]
        raise IsolationError, "go: `#{changes}` changes after it is set. Copy it first: value = #{changes}" if changes

        name = error.message[CAPTURED, 1]&.to_sym
        raise IsolationError, "go: #{error.message}" if name.nil? || copies.key?(name)

        name
      end
    end
  end
end
