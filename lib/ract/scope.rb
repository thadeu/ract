# frozen_string_literal: true

module Ract
  # Runs the work of a task and the blocks that it left with `defer`.
  module Scope
    KEY = :ract_deferred

    def self.settle(&)
      [:ok, run(&)]
    rescue Exception => e # rubocop:disable Lint/RescueException
      [:error, e]
    end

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
