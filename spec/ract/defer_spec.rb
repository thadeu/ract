# frozen_string_literal: true

RSpec.describe 'defer' do
  let(:log) { Ract.make(:chan, 10) }

  def entries = collect(log.close)

  def build(&) = Class.new { include Ract::Async }.tap { |klass| klass.class_eval(&) }

  it 'runs at the end, the last one first, as in Go' do
    klass = build do
      async def run(log)
        defer { log << 1 }
        defer { log << 2 }
        log << :work
      end
    end
    klass.new.run(log).value

    expect(entries).to eq([:work, 2, 1])
  end

  it 'does not change the value' do
    klass = build do
      async def run
        defer { :other }
        :value
      end
    end

    expect(klass.new.run.value).to eq(:value)
  end

  it 'runs inside go' do
    klass = build do
      def run(log)
        go do
          defer { log << :closed }
          log << :work
        end
      end
    end
    klass.new.run(log).value

    expect(entries).to eq([:work, :closed])
  end

  it 'runs when the work fails' do
    klass = build do
      async def run(log)
        defer { log << :closed }
        raise 'broken'
      end
    end

    expect { klass.new.run(log).value }.to raise_error('broken')
    expect(entries).to eq([:closed])
  end

  it 'runs the others when one fails, and raises its error' do
    klass = build do
      async def run(log)
        defer { log << :first }
        defer { raise 'in defer' }
        defer { log << :last }
      end
    end

    expect { klass.new.run(log).value }.to raise_error('in defer')
    expect(entries).to eq([:last, :first])
  end

  it 'accepts a defer inside a defer' do
    klass = build do
      async def run(log)
        defer { defer { log << :inner } }
      end
    end
    klass.new.run(log).value

    expect(entries).to eq([:inner])
  end

  it 'belongs to its own task' do
    klass = build do
      async def outer(log)
        defer { log << :outer }
        inner(log).value
        log << :after_inner
      end

      async def inner(log)
        defer { log << :inner }
      end
    end
    klass.new.outer(log).value

    expect(entries).to eq([:inner, :after_inner, :outer])
  end

  it 'refuses to run outside a task' do
    klass = build { def run = defer { 1 } }

    expect { klass.new.run }.to raise_error(Ract::Error, 'defer: use it inside go or async def')
  end

  it 'refuses a call without a block' do
    klass = build { async def run = defer }

    expect { klass.new.run.value }.to raise_error(ArgumentError, 'defer: pass a block')
  end
end
