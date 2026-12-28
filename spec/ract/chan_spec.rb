# frozen_string_literal: true

RSpec.describe Ract::Chan do
  def chan(size = 0) = Ract.make(:chan, size)

  def waiting?(thread) = eventually? { thread.status == 'sleep' }

  it 'passes a value from a go' do
    ch = chan
    Ract.go { ch << 'ping' }

    expect(ch.take).to eq('ping')
  end

  it 'keeps the order' do
    ch = chan(3)
    ch << 1 << 2 << 3

    expect([ch.take, ch.take, ch.take]).to eq([1, 2, 3])
  end

  it 'sends a copy that the taker can change' do
    ch = chan(1)
    list = [+'a']
    ch << list
    copy = ch.take
    copy.first << 'b'

    expect([list, copy]).to eq([['a'], ['ab']])
  end

  it 'passes a chan inside a chan, as the same one' do
    outer = chan(1)
    inner = chan(1)
    outer << inner

    expect(outer.take).to be(inner)
  end

  it 'refuses a value that cannot be copied, and stays in use' do
    ch = chan(1)

    expect { ch << $stdout }.to raise_error(Ract::IsolationError, /cannot send the value/)
    expect((ch << 1).take).to eq(1)
  end

  it 'refuses an invalid size' do
    [-1, 1.5, 'a', nil].each do |size|
      expect { chan(size) }.to raise_error(ArgumentError, /the size must be 0 or more/)
    end
  end

  it 'can be used by an object captured by go' do
    ch = chan(1)
    Ract.go { [ch.cap, ch.frozen?] }.value => [cap, frozen]

    expect([cap, frozen]).to eq([1, true])
  end

  describe 'waiting' do
    it 'holds the sender without a buffer until someone takes' do
      ch = chan
      sender = Thread.new { ch << 1 }

      expect(waiting?(sender)).to be(true)
      expect(ch.len).to eq(0)
      expect(ch.take).to eq(1)
      expect(sender.join(2)).to be(sender)
    end

    it 'holds the sender only when the buffer is full' do
      ch = chan(2)
      ch << 1 << 2
      sender = Thread.new { ch << 3 }

      expect(waiting?(sender)).to be(true)
      expect([ch.take, ch.take, ch.take]).to eq([1, 2, 3])
    end

    it 'holds the taker until someone sends' do
      ch = chan
      taker = Thread.new { ch.take }

      expect(waiting?(taker)).to be(true)
      ch << :late
      expect(taker.value).to eq(:late)
    end

    it 'gives each value to one taker only' do
      ch = chan
      takers = 4.times.map { Thread.new { ch.take } }
      4.times { |value| ch << value }

      expect(takers.map(&:value)).to contain_exactly(0, 1, 2, 3)
    end

    it 'does not lose a value to a taker that gave up' do
      ch = chan
      expect { Timeout.timeout(0.05) { ch.take } }.to raise_error(Timeout::Error)

      Thread.new { ch << :kept }

      expect(ch.take).to eq(:kept)
    end

    it 'keeps every value, in order, when the takers are killed' do
      ch = chan(300)
      300.times { |n| ch << n }
      ch.close
      found = []

      while found.size < 300
        taker = Thread.new { found << ch.take }
        sleep(rand * 0.0002)
        taker.kill.join
        break if ch.len.zero?
      end

      expect(found).to eq((0...300).to_a)
    end

    it 'keeps a value that the broker already gave to an interrupted taker' do
      ch = chan(2)
      ch << 1 << 2
      allow(Ract::Broker).to receive(:post).and_wrap_original do |post, *message|
        post.call(*message)
        sleep(0.05) # the answer is in the port by now
        raise Interrupt
      end

      expect { ch.take }.to raise_error(Interrupt)
      allow(Ract::Broker).to receive(:post).and_call_original
      expect([ch.take, ch.take]).to eq([1, 2])
    end

    it 'gives a returned value to the next one that waits' do
      ch = chan(1)
      ch << :kept
      port = Ractor::Port.new.tap(&:close)
      ch.broker.send([port, :select, [[:take, ch.id]], true])

      expect(ch.take).to eq(:kept)
    end

    it 'tells the broker when a taker gives up' do
      allow(Ract::Broker).to receive(:notify).and_call_original
      Timeout.timeout(0.05) { chan.take } rescue nil

      expect(Ract::Broker).to have_received(:notify).with(anything, anything, :cancel)
    end

    it 'does not deliver the value of a sender that gave up' do
      ch = chan
      expect { Timeout.timeout(0.05) { ch << :old } }.to raise_error(Timeout::Error)

      Thread.new { ch << :new }

      expect(ch.take).to eq(:new)
    end
  end

  describe 'len and cap' do
    it 'counts what waits in the buffer' do
      ch = chan(3)
      ch << 1 << 2

      expect([ch.len, ch.cap]).to eq([2, 3])
    end

    it 'is 0 without a buffer' do
      expect([chan.len, chan.cap]).to eq([0, 0])
    end
  end

  describe 'close' do
    it 'still gives what was in the buffer' do
      ch = chan(2)
      ch << 1 << 2
      ch.close

      expect([ch.receive, ch.receive, ch.receive]).to eq([[1, true], [2, true], [nil, false]])
    end

    it 'tells a nil that was sent from a closed chan' do
      ch = chan(1)
      ch << nil
      ch.close

      expect([ch.receive, ch.receive]).to eq([[nil, true], [nil, false]])
    end

    it 'gives nil to every taker that waits' do
      ch = chan
      takers = 3.times.map { Thread.new { ch.receive } }
      takers.each { |taker| waiting?(taker) }
      ch.close

      expect(takers.map(&:value)).to all(eq([nil, false]))
    end

    it 'raises in the sender that waits' do
      ch = chan
      sender = Thread.new { (ch << 1) rescue $! }
      waiting?(sender)
      ch.close

      expect(sender.value).to be_a(Ract::Closed)
    end

    it 'refuses a send' do
      expect { chan(1).close << 1 }.to raise_error(Ract::Closed, 'send on closed chan')
    end

    it 'refuses a second close' do
      expect { chan.close.close }.to raise_error(Ract::Closed, 'close of closed chan')
    end
  end

  describe 'each' do
    it 'yields until the chan closes, nil included' do
      ch = chan(3)
      ch << 1 << nil << 3
      ch.close

      expect(collect(ch)).to eq([1, nil, 3])
    end

    it 'gives an enumerator without a block' do
      ch = chan(2)
      ch << 1 << 2
      ch.close

      expect(ch.each.map { |value| value * 2 }).to eq([2, 4])
    end

    it 'stops with break, and leaves the rest' do
      ch = chan(2)
      ch << 1 << 2
      ch.each { break }

      expect(ch.take).to eq(2)
    end

    it 'shares the values among workers' do
      jobs = chan
      results = chan(100)
      workers = 4.times.map { Ract.go { jobs.each { |job| results << (job * 2) } } }

      50.times { |job| jobs << job }
      jobs.close
      Ract.all(workers)

      expect(collect(results.close).sort).to eq(50.times.map { |job| job * 2 })
    end
  end

  it 'builds a pipeline' do
    numbers = chan
    squares = chan
    Ract.go { (1..5).each { |n| numbers << n } && numbers.close }
    Ract.go { numbers.each { |n| squares << (n * n) } && squares.close }

    expect(collect(squares)).to eq([1, 4, 9, 16, 25])
  end

  it 'limits how many run together, as a semaphore' do
    slots = chan(2)
    running = chan(20)
    tasks = 6.times.map do
      Ract.go do
        slots << true
        running << slots.len
        Work.nap(0.02)
        slots.take
      end
    end
    Ract.all(tasks)

    expect(collect(running.close)).to all(be <= 2)
  end

  it 'loses nothing with many senders and takers' do
    ch = chan(3)
    senders = 5.times.map { |sender| Ract.go { 100.times { |n| ch << ((sender * 100) + n) } } }
    takers = 5.times.map { Ract.go { ch.each.to_a } }

    Ract.all(senders)
    ch.close

    expect(Ract.all(takers).flatten.sort).to eq((0...500).to_a)
  end

  it 'says what it is' do
    expect(chan.inspect).to match(/\A#<Ract::Chan \d+>\z/)
  end
end
