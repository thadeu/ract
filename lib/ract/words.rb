# frozen_string_literal: true

module Ract
  # What `include Ract` adds to the instances and to the class.
  module Words
    private

    def go(&) = Ract.go(&)
    alias ract go

    def defer(&block) = Scope.defer(block)
  end

  # What `include Ract` adds to the class: `async def`.
  module Async
    JOBS = ['Sidekiq::Job', 'ActiveJob::Base'].freeze
    NAME = /\A[[:word:]]+[?!]?\z/

    # Makes the method run in the background and return a Task.
    def async(name)
      owner = @ract_singleton == name ? singleton_class : self
      check_async(name)

      work = :"__async_#{owner.object_id}_#{name}"
      visibility = visibility_of(owner, name)

      owner.alias_method(work, name)
      owner.class_eval("def #{name}(...) = Ract.background { #{work}(...) }", __FILE__, __LINE__)
      owner.__send__(visibility, name)
      owner.__send__(:private, work)

      name
    end

    def method_added(name)
      @ract_singleton = nil
      super
    end

    def singleton_method_added(name)
      @ract_singleton = name
      super
    end

    private

    def check_async(name)
      raise ArgumentError, "async def #{name}: use a plain name" unless name.match?(NAME)
      return unless name == :perform && job?

      raise ArgumentError, 'async def perform: the job would finish before the work. Use a plain def'
    end

    def job?
      JOBS.any? { |job| Object.const_defined?(job) && self < Object.const_get(job) }
    end

    def visibility_of(owner, name)
      return :private if owner.private_method_defined?(name)

      owner.protected_method_defined?(name) ? :protected : :public
    end
  end
end
