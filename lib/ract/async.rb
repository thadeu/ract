# frozen_string_literal: true

module Ract
  # Gives a class the words `go`, `ract` and `defer`, and `async def`.
  #
  #   class Report
  #     include Ract::Async
  #   end
  module Async
    def self.included(base)
      return base.extend(self, AsyncDef) unless base == Object

      # At the top level, every class and every module gets them, and `async def` is called on main.
      Module.include(AsyncDef)
      TOPLEVEL_BINDING.receiver.define_singleton_method(:async) { |name| Object.__send__(:async, name) }
    end

    private

    def go(&) = Ract.go(&)
    alias ract go

    def defer(&block) = Scope.defer(block)
  end

  # What makes `async def` work in the body of a class. It stays out of Async, whose constants every class would see.
  module AsyncDef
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
