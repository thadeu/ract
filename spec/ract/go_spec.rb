# frozen_string_literal: true

RSpec.describe 'go' do
  let(:shop) { Shop.new }

  it 'returns the value of the block' do
    expect(Ract.go { 6 * 7 }.value).to eq(42)
  end

  describe 'ract, the other name of go' do
    let(:shop) do
      Class.new(Shop) do
        def taxed(value) = ract { value * @tax }
        def self.main? = ract { Ractor.main? }
      end
    end

    it 'runs the block in parallel, with the variables of the object' do
      expect([shop.new.taxed(5).value, shop.main?.value]).to eq([10, false])
    end

    it 'is private, as go is' do
      expect { shop.new.ract { 1 } }.to raise_error(NoMethodError, /private method/)
    end

    it 'works at the top level, and next to the module' do
      expect(Script.run('include Ract::Async; puts ract { 6 * 7 }.value; p Ract')).to eq("42\nRact\n")
    end
  end

  it 'keeps nil and false as values' do
    expect([Ract.go { nil }.value, Ract.go { false }.value]).to eq([nil, false])
  end

  it 'runs outside the main Ractor' do
    expect(Ract.go { Ractor.main? }.value).to be(false)
  end

  it 'starts at once, before anyone asks for the value' do
    done = Ract.make(:chan, 1)
    Ract.go { done << :ran }

    expect(done.take).to eq(:ran)
  end

  it 'does not hold the caller' do
    expect(seconds { Ract.go { Work.nap(1) } }).to be < 0.5
  end

  it 'runs many blocks at the same time' do
    expect(seconds { Ract.all(5.times.map { Ract.go { Work.nap(0.3) } }) }).to be < 1
  end

  it 'refuses a call without a block' do
    expect { Ract.go }.to raise_error(ArgumentError, /go: pass a block/)
  end

  it 'refuses a symbol as the block' do
    expect { Ract.go(&:upcase) }.to raise_error(ArgumentError, /go: pass a block/)
  end

  it 'refuses the result of a method, as in go work(10)' do
    expect { shop.instance_exec { go 10 } }.to raise_error(ArgumentError)
  end

  it 'accepts a class with call' do
    stub_const('Double', Class.new { def self.call(value) = value * 2 })

    expect(Ract.go { Double.call(4) }.value).to eq(8)
  end

  describe 'what the block reads' do
    it 'reads instance variables' do
      expect(shop.price(10).value).to eq(20)
    end

    it 'calls private methods of the object' do
      expect(shop.total([1, 2, 3]).value).to eq(12)
    end

    it 'works inside another go' do
      expect(shop.nested.value).to eq([2, 4])
    end

    it 'reads many local variables' do
      name = +'ana'
      list = [1, [2, 3]]
      options = { tags: ['a', 'b'] }

      expect(Ract.go { [name.upcase, list.flatten.sum, options[:tags].size] }.value).to eq(['ANA', 6, 2])
    end

    it 'reads the variable of each turn of a loop' do
      tasks = ['a', 'b', 'c'].map { |letter| Ract.go { letter * 2 } }

      expect(Ract.all(tasks)).to eq(['aa', 'bb', 'cc'])
    end

    it 'reads a class as self' do
      report = Class.new do
        include Ract::Async

        def self.run = go { double(4) }
        def self.double(value) = value * 2
      end

      expect(report.run.value).to eq(8)
    end

    it 'sees the value of the moment of the go' do
      list = [1, 2]
      gate = Ract.make(:chan)
      task = Ract.go { [gate.take, list.sum] }

      list << 100
      gate << :open

      expect(task.value).to eq([:open, 3])
    end
  end

  describe 'the original' do
    it 'stays free to change' do
      name = +'ana'
      list = [+'a']
      Ract.go { [name, list] }.value

      expect([name.frozen?, list.frozen?, list.first.frozen?]).to all(be(false))
    end

    it 'stays free to change when the go fails to start' do
      list = [1]
      file = $stdout

      expect { Ract.go { [list, file] } }.to raise_error(Ract::IsolationError)
      expect { list << 2 }.not_to raise_error
      expect(file).to be($stdout)
    end

    it 'keeps the object as it was' do
      shop.price(1).value

      expect([shop.frozen?, shop.sold.frozen?]).to eq([false, false])
    end

    it 'is right when many threads use go on the same variable' do
      list = [1, 2, 3]
      threads = 8.times.map { Thread.new { 20.times.map { Ract.go { list.sum } }.map(&:value) } }

      expect(threads.flat_map(&:value)).to all(eq(6))
      expect(list).not_to be_frozen
    end
  end

  it 'does not show the frozen copy to a thread that changes the same list' do
    list = []
    stop = false
    burst = -> { 50.times { list << 1 } && list.clear && sleep(0.00001) }
    writers = 3.times.map { Thread.new { burst.call until stop } }
    writers.each { |writer| writer.report_on_exception = false }

    finish = Time.now + 2
    Ract::Isolate.call(proc { list.size }) while Time.now < finish
    stop = true

    expect { writers.each(&:value) }.not_to raise_error
  end

  it 'keeps the priority of the thread' do
    list = [1]
    Thread.current.priority = 1
    Ract.go { list.size }

    expect(Thread.current.priority).to eq(1)
  ensure
    Thread.current.priority = 0
  end

  describe 'what it refuses' do
    it 'does not change an instance variable' do
      expect { shop.change_tax.value }.to raise_error(FrozenError)
      expect(shop.price(1).value).to eq(2)
    end

    it 'does not change a list from outside' do
      expect { shop.sell(3).value }.to raise_error(FrozenError)
      expect(shop.sold).to eq([1, 2])
    end

    it 'names the variable that changes after it is set' do
      count = 1
      count += 1

      expect { Ract.go { count } }.to raise_error(Ract::IsolationError, /`count` changes after it is set/)
    end

    it 'names the variable that cannot be copied' do
      File.open(__FILE__) do |file|
        expect { Ract.go { file.read } }.to raise_error(Ract::IsolationError, /cannot copy `file`/)
      end
    end

    it 'names the class of an object that cannot be copied' do
      stub_const('Logbook', Class.new { include Ract::Async; def initialize = @out = $stdout; def run = go { @out } })

      expect { Logbook.new.run }.to raise_error(Ract::IsolationError, /cannot copy self \(Logbook\)/)
    end

    it 'does not copy self when the block does not use it' do
      stub_const('Logbook', Class.new do
        include Ract::Async; def initialize = @out = $stdout

        def run(value)
          go { value + 1 }
        end
      end)

      expect(Logbook.new.run(1).value).to eq(2)
    end
  end
end
