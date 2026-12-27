# frozen_string_literal: true

RSpec.describe 'async def' do
  def build(&) = Class.new { include Ract::Async }.tap { |klass| klass.class_eval(&) }

  it 'returns a task and does not hold the caller' do
    klass = build { async def slow = sleep(0.3) && :done }
    task = nil

    expect(seconds { task = klass.new.slow }).to be < 0.2
    expect(task).to be_a(Ract::Task)
    expect(task.value).to eq(:done)
  end

  it 'runs many calls at the same time' do
    klass = build { async def slow = sleep(0.3) }
    object = klass.new

    expect(seconds { Ract.all(5.times.map { object.slow }) }).to be < 1
  end

  it 'passes every kind of argument' do
    klass = build do
      async def all(first, *rest, key:, **others, &block) = [first, rest, key, others, block.call]
    end

    expect(klass.new.all(1, 2, 3, key: 4, more: 5) { 6 }.value).to eq([1, [2, 3], 4, { more: 5 }, 6])
  end

  it 'reads and changes the object itself' do
    klass = build do
      attr_reader :name

      async def rename(name) = @name = name
    end
    object = klass.new
    object.rename('ana').value

    expect(object.name).to eq('ana')
  end

  it 'raises the error of the method in value' do
    klass = build { async def broken = raise(KeyError, 'no id') }

    expect { klass.new.broken.value }.to raise_error(KeyError, 'no id')
  end

  it 'works in class methods' do
    klass = build { async def self.find(id) = [self, id] }

    expect(klass.find(3).value).to eq([klass, 3])
  end

  it 'does not mix a class method with an instance method of the same name' do
    klass = build do
      def find = :instance
      async def self.find = :class
    end

    expect([klass.new.find, klass.find.value]).to eq([:instance, :class])
  end

  it 'marks the instance method when a class method of the same name came first' do
    klass = build do
      def self.find = :class
      async def find = :instance
    end

    expect([klass.find, klass.new.find.value]).to eq([:class, :instance])
  end

  it 'works in class << self' do
    klass = Class.new do
      class << self
        include Ract::Async

        async def find = :found
      end
    end

    expect(klass.find.value).to eq(:found)
  end

  it 'works in a module that other classes include' do
    mod = Module.new do
      include Ract::Async

      async def name = self.class.superclass
    end

    expect(Class.new(String) { include mod }.new.name.value).to eq(String)
  end

  it 'marks a method defined before' do
    klass = build do
      def self.third = 3
      def first = 1
      def second = 2
      async :first
    end

    expect([klass.new.first.value, klass.new.second]).to eq([1, 2])
  end

  it 'accepts names with ? and !' do
    klass = build do
      async def paid? = true
      async def pay! = :paid
    end

    expect([klass.new.paid?.value, klass.new.pay!.value]).to eq([true, :paid])
  end

  it 'refuses operators and setters' do
    expect { build { async def +(other) = other } }.to raise_error(ArgumentError, /async def \+/)
    expect { build { async def name=(name); end } }.to raise_error(ArgumentError, /async def name=/)
  end

  it 'returns the name, as def does' do
    name = nil
    build { name = async def work = 1 }

    expect(name).to eq(:work)
  end

  describe 'visibility' do
    it 'keeps private async def private' do
      klass = build do
        def run = secret.value
        private async def secret = 7
      end

      expect(klass.new.run).to eq(7)
      expect { klass.new.secret }.to raise_error(NoMethodError, /private/)
    end

    it 'keeps a method under private private' do
      klass = build do
        def run = secret.value

        private

        async def secret = 7
      end

      expect(klass.new.run).to eq(7)
      expect { klass.new.secret }.to raise_error(NoMethodError, /private/)
    end

    it 'keeps a protected method protected' do
      klass = build do
        def same?(other) = other.code.value == 1

        protected

        async def code = 1
      end

      expect(klass.new.same?(klass.new)).to be(true)
      expect { klass.new.code }.to raise_error(NoMethodError, /protected/)
    end
  end

  describe 'inheritance' do
    let(:parent) { build { async def name = 'parent' } }

    it 'reaches the subclass' do
      expect(Class.new(parent).new.name.value).to eq('parent')
    end

    it 'lets the subclass override, with super as a task' do
      child = Class.new(parent) { async def name = "child of #{super.value}" }

      expect(child.new.name.value).to eq('child of parent')
      expect(parent.new.name.value).to eq('parent')
    end

    it 'lets the subclass use a plain def' do
      child = Class.new(parent) { def name = 'plain' }

      expect(child.new.name).to eq('plain')
    end
  end

  it 'works inside go' do
    stub_const('Reader', build { def run = go { read.value }; async def read = Ractor.main? })

    expect(Reader.new.run.value).to be(false)
  end

  it 'keeps the words private' do
    klass = build { nil }

    expect { klass.new.go { 1 } }.to raise_error(NoMethodError, /private/)
    expect { klass.new.defer { 1 } }.to raise_error(NoMethodError, /private/)
  end

  it 'calls the method_added of the class' do
    names = []
    klass = Class.new do
      include Ract::Async

      define_singleton_method(:method_added) { |name| names << name; super(name) }
      async def work = 1
    end

    expect(klass.new.work.value).to eq(1)
    expect(names).to include(:work)
  end

  it 'knows a private method from the class method with the same name' do
    klass = Class.new do
      include Ract::Async

      def self.load = :class
      def run = load.value

      private

      async def load = :instance
    end

    expect([klass.load, klass.new.run]).to eq([:class, :instance])
  end

  it 'adds nothing to the classes that do not include Ract::Async' do
    expect([Object.new.respond_to?(:go, true), Class.new.respond_to?(:async, true)]).to eq([false, false])
  end
end
