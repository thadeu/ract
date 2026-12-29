# frozen_string_literal: true

RSpec.describe Ract::WaitGroup do
  let(:group) { Ract.make(:wait_group) }

  it 'waits for every task' do
    done = Ract.make(:chan, 3)
    3.times { |n| group.go { done << Work.nap(n * 0.05) } }
    group.wait

    expect(done.len).to eq(3)
  end

  it 'starts the tasks before the wait' do
    done = Ract.make(:chan)
    group.go { done << :ran }

    expect(done.take).to eq(:ran)
  end

  it 'gives the task, with its value' do
    expect(group.go { 6 * 7 }.value).to eq(42)
  end

  it 'does not wait when nothing runs' do
    expect(group.wait).to be(group)
  end

  it 'lets many wait' do
    group.add
    waiters = 3.times.map { Thread.new { group.wait && :free } }
    waiters.each { |waiter| eventually? { waiter.status == 'sleep' } }
    group.done

    expect(waiters.map(&:value)).to all(eq(:free))
  end

  it 'counts by hand with add and done' do
    released = Ract.make(:chan, 1)
    group.add(2)
    waiter = Thread.new { group.wait && (released << true) }

    group.done
    expect(waiter.join(0.1)).to be_nil

    group.done
    expect(released.take).to be(true)
  end

  it 'works inside go' do
    wg = group.add
    Ract.go { wg.done }

    expect(wg.wait).to be(wg)
  end

  it 'can be used again after a wait' do
    done = Ract.make(:chan, 2)
    2.times { |n| group.go { done << n } && group.wait }

    expect(done.len).to eq(2)
  end

  it 'refuses a negative counter, and keeps the count' do
    group.add

    expect { group.add(-2) }.to raise_error(Ract::Error, 'negative wait group counter')
    expect(group.done.wait).to be(group)
  end

  it 'refuses an amount that is not a whole number, and keeps the count' do
    ['1', nil, 1.5].each do |amount|
      expect { group.add(amount) }.to raise_error(ArgumentError, "add: expected an Integer, got #{amount.class}")
    end

    expect(group.wait).to be(group)
  end

  it 'does not count a task that failed to start' do
    allow(Ract).to receive(:spawn).and_raise(ThreadError, "can't create Thread")

    expect { group.go { 1 } }.to raise_error(ThreadError)
    expect(Timeout.timeout(2) { group.wait }).to be(group)
  end

  it 'refuses a block that cannot be copied, and does not count it' do
    file = $stdout

    expect { group.go { file } }.to raise_error(Ract::IsolationError)
    expect(group.wait).to be(group)
  end

  describe 'errors' do
    it 'raises the first one, after the others end' do
      done = Ract.make(:chan, 1)
      group.go { Work.fail('bad file', ArgumentError) }
      group.go { done << Work.nap(0.1, :ended) }

      expect { group.wait }.to raise_error(ArgumentError, 'bad file')
      expect(done.len).to eq(1)
    end

    it 'keeps only the first error' do
      group.go { Work.fail('first') }.value rescue nil
      group.go { Work.fail('second') }

      expect { group.wait }.to raise_error('first')
    end

    it 'raises it in every wait' do
      group.go { Work.fail('broken') }

      2.times { expect { group.wait }.to raise_error('broken') }
    end

    it 'keeps the text of an error that cannot be copied' do
      stub_const('FileError', Class.new(StandardError) { def initialize(text) = (@io = $stdout.class.new(1)) && super })
      group.go { Work.fail('closed', FileError) }

      expect { group.wait }.to raise_error(Ract::Error, 'FileError: closed')
    end
  end

  it 'says what it is' do
    expect(group.inspect).to match(/\A#<Ract::WaitGroup \d+>\z/)
  end
end
