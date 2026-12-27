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
    private

    # Makes the method run in the background and return a Task.
    def async(name)
      check_async(name)
      owner = async_owner(name, caller_locations(1, 1).first)

      work = :"__async_#{owner.object_id}_#{name}"
      visibility = visibility_of(owner, name)

      owner.alias_method(work, name)
      owner.class_eval("def #{name}(...) = Ract.background { #{work}(...) }", __FILE__, __LINE__)
      owner.__send__(visibility, name)
      owner.__send__(:private, work)

      name
    end

    # `async def self.x` gives only the name. When the class has both, the line tells which one it is.
    def async_owner(name, call)
      return self unless own_method?(singleton_class, name)
      return singleton_class unless own_method?(self, name)

      line = singleton_class.instance_method(name).source_location.first(2)

      line == [call.path, call.lineno] ? singleton_class : self
    end

    def own_method?(owner, name)
      owner.method_defined?(name, false) || owner.private_method_defined?(name, false)
    end

    def check_async(name)
      raise ArgumentError, "async def #{name}: use a plain name" unless name.match?(ASYNC_NAME)
      return unless name == :perform && job?

      raise ArgumentError, 'async def perform: the job would finish before the work. Use a plain def'
    end

    def job?
      ASYNC_JOBS.any? { |job| Object.const_defined?(job) && self < Object.const_get(job) }
    end

    def visibility_of(owner, name)
      return :private if owner.private_method_defined?(name)

      owner.protected_method_defined?(name) ? :protected : :public
    end
  end
end
