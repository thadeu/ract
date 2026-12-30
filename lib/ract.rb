# frozen_string_literal: true

require 'ract/version'
require 'ract/errors'
require 'ract/scope'
require 'ract/task'
require 'ract/isolate'
require 'ract/broker'
require 'ract/broker/contexts'
require 'ract/broker/server'
require 'ract/chan'
require 'ract/context'
require 'ract/wait_group'
require 'ract/select'
require 'ract/async'

# Go in Ruby: parallel blocks, background methods, chans and select.
#
#   class Report
#     include Ract::Async
#
#     def totals = Ract.all((1..12).map { |month| go { total(month) } })
#
#     async def rates = JSON.parse(Net::HTTP.get(RATES))
#   end
module Ract
  MAKERS = { chan: Chan, wait_group: WaitGroup }.freeze

  ASYNC_JOBS = ['Sidekiq::Job', 'ActiveJob::Base'].freeze
  ASYNC_NAME = /\A[[:word:]]+[?!]?\z/
  private_constant :MAKERS, :ASYNC_JOBS, :ASYNC_NAME

  class << self
    # Wraps the work of each `async def`. The Railtie sets it.
    attr_writer :context

    # Runs the block in parallel, in a Ractor, with a frozen copy of what it reads.
    def go(&block)
      work = Isolate.call(block)

      spawn(work) { |job| Scope.settle(&job) }
    end

    # Waits for the tasks and returns their values, in order. Raises the first error.
    def all(*tasks, timeout: nil)
      tasks = tasks.flatten
      other = tasks.find { |task| !task.is_a?(Task) }
      raise ArgumentError, "Ract.all: expected tasks, got #{other.class}" if other

      deadline = timeout && (now + timeout)

      tasks.map { |task| task.value(timeout: deadline && [deadline - now, 0].max) }
    end
    alias take all

    # make(:chan), make(:chan, 100) or make(:wait_group)
    def make(kind, *)
      maker = MAKERS[kind] or raise ArgumentError, "make: use :chan or :wait_group, not #{kind.inspect}"

      maker.new(*)
    end

    # Tells tasks when to stop: context(timeout: 5), context(deadline: time), or call its cancel.
    # With a block, cancels it at the end of the block.
    def context(**, &) = Context.open(**, &)

    # Waits for the first chan that is ready. With a block, each case has its own
    # block. Without one, returns the case for a case/in.
    def select(*items, **, &)
      return Select.match(items, **) unless block_given?

      Select.new.tap(&).run
    end

    # @api private
    # Runs the block in a Thread. Every `async def` method calls it.
    def background(&work)
      work = @context.call(work) if Ractor.main? && @context

      Task.new(Thread.new { Scope.settle(&work) })
    end

    # @api private
    def spawn(*args, &)
      Broker.current if Ractor.main?

      runner = Ractor.new(args, Ractor.shareable_proc(&)) do |list, work|
        Thread.current.report_on_exception = false

        work.call(*list)
      end

      Task.new(runner)
    end

    private

    def append_features(base)
      raise Error, "#{base}: use include Ract::Async"
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end

require 'ract/railtie' if defined?(Rails::Railtie)
