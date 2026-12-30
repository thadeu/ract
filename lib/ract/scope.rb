# frozen_string_literal: true

module Ract
  # Runs the work of a task and the blocks that it left with `defer`.
  module Scope
    KEY = :ract_deferred

    def self.settle(&)
      [:ok, run(&)]
    rescue Exception => e # rubocop:disable Lint/RescueException
      report(e)

      [:error, e]
    end

    # As a Ruby thread does: without this, an error of a task that nobody waits for is lost.
    def self.report(error)
      return unless Thread.report_on_exception

      # Whoever canceled the work knows that it ends
      return if error.is_a?(SystemExit) || error.is_a?(Canceled)

      warn "Ract: a task ended with an error\n#{error.full_message(highlight: false)}"
    end
    private_class_method :report

    def self.run
      deferred = Thread.current[KEY] = []

      yield
    ensure
      unwind(deferred)
    end

    def self.defer(block)
      raise ArgumentError, 'defer: pass a block' unless block

      deferred = Thread.current[KEY]
      raise Error, 'defer: use it inside go or async def' unless deferred

      deferred << block
      nil
    end

    def self.unwind(deferred)
      deferred.pop.call until deferred.empty?
    ensure
      unwind(deferred) unless deferred.empty?
    end
    private_class_method :unwind
  end
end
