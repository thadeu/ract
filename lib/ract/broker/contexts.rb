# frozen_string_literal: true

module Ract
  module Broker
    # The contexts of the server. Each one belongs to a chan, its `done`, and has the same id.
    module Contexts
      Context = Struct.new(:id, :parent, :children, :timer, :limit, :cause, :watchers, :outcome)

      def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private

      def make_context(port, id, parent_id, deadline = nil, *why)
        parent = @contexts[parent_id]
        limit, cause = why
        context = @contexts[id] = Context.new(id, parent, {}, nil, limit, cause, [], nil)

        if parent&.outcome
          finish_context(context, parent.outcome)
        else
          parent.children[id] = context if parent
          context.timer = @timers.add(deadline, id) if deadline
        end

        answer(port, :ok)
      end

      def cancel_context(port, id, cause)
        finish_context(@contexts[id], [:canceled, cause])
        answer(port, :ok)
      end

      # Answers with how the context ended, or nil. With nil, the port gets one more message at the end.
      def watch(port, id)
        context = @contexts[id]

        context.watchers << port unless context.outcome
        answer(port, [context.outcome])
      end

      def expire
        while (id = @timers.shift(Contexts.now))
          context = @contexts[id]
          finish_context(context, [:deadline, context.cause, context.limit])
        end
      end

      # Everyone hears why before any `done` closes: who wakes up from `done` asks for the reason at once.
      def finish_context(context, outcome)
        return if context.outcome

        leave(context)
        ended = family(context).each { |member| member.outcome = outcome }

        ended.flat_map(&:watchers).each { |port| answer(port, outcome) }
        ended.each { |member| retire(member) }
      end

      def retire(context)
        @timers.delete(context.timer) if context.timer
        context.children.clear
        context.watchers.clear
        shut(@items[context.id])
      end

      # The context and all that was made from it. Not recursive, for a very deep one would end the broker.
      def family(context)
        found = [context]
        found.each { |member| found.concat(member.children.values) }
      end

      def leave(context)
        @timers.delete(context.timer) if context.timer
        context.parent&.children&.delete(context.id)
      end

      # What has to happen, and when: the closest first.
      class Timers
        # `receive` refuses a timeout too large for a Time, so a far one takes many turns
        LONGEST = 3600 # seconds

        def initialize = @list = []

        def add(time, id)
          timer = [time, id]
          @list.insert(position(timer), timer)

          timer
        end

        def delete(timer)
          index = position(timer)

          @list.delete_at(index) if @list[index] == timer
        end

        # Seconds until the next one, or nil.
        def pause(now) = @list.empty? ? nil : (@list.first.first - now).clamp(0, LONGEST)

        def shift(now)
          @list.shift.last if @list.first && @list.first.first <= now
        end

        private

        def position(timer) = @list.bsearch_index { |other| (other <=> timer) >= 0 } || @list.size
      end
    end
  end
end
