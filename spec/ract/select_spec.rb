# frozen_string_literal: true

RSpec.describe 'Ract.select' do
  let(:jobs) { Ract.make(:chan, 5) }
  let(:done) { Ract.make(:chan, 5) }

  def chan(size = 0) = Ract.make(:chan, size)

  describe 'with case/in' do
    def read(...)
      case Ract.select(...)
      in { chan: ^(jobs), ok: false } then :closed
      in [^(jobs), { type: :email, to: }] then [:email, to]
      in [^(jobs), :sent] then :sent
      in [^(jobs), other] then [:job, other]
      in [^(done), _] then :done
      in :timeout then :timeout
      in :default then :default
      end
    end

    it 'says which chan the value came from' do
      jobs << 1
      expect(read(jobs, done)).to eq([:job, 1])

      done << 1
      expect(read(jobs, done)).to eq(:done)
    end

    it 'reads the content of the message' do
      jobs << { type: :email, to: 'ana' }

      expect(read(jobs, done)).to eq([:email, 'ana'])
    end

    it 'tells a closed chan' do
      expect(read(jobs.close)).to eq(:closed)
    end

    it 'sends' do
      expect(read([jobs, 7])).to eq(:sent)
      expect(jobs.take).to eq(7)
    end

    it 'sends nil' do
      expect(read([jobs, nil])).to eq(:sent)
      expect(jobs.receive).to eq([nil, true])
    end

    it 'gives up after the time' do
      time = seconds { expect(read(jobs, done, after: 0.1)).to eq(:timeout) }

      expect(time).to be_between(0.09, 1)
    end

    it 'does not wait with a time of 0 or less' do
      expect([read(jobs, after: 0), read(jobs, after: -1)]).to eq([:timeout, :timeout])
    end

    it 'does not wait with default' do
      expect(read(jobs, done, default: true)).to eq(:default)
    end

    it 'prefers a case that is ready to default and to the time' do
      jobs << 1 << 2

      expect([read(jobs, default: true), read(jobs, after: 0)]).to eq([[:job, 1], [:job, 2]])
    end

    it 'has readers too' do
      jobs << 5
      found = Ract.select(jobs)

      expect([found.chan, found.value, found.ok]).to eq([jobs, 5, true])
    end
  end

  describe 'with a block' do
    it 'runs the case that is ready and returns its value' do
      jobs << 5
      value = Ract.select do |on|
        on.take(jobs) { |job| job * 2 }
        on.take(done) { :done }
      end

      expect(value).to eq(10)
    end

    it 'says if the chan is closed' do
      jobs.close

      expect(Ract.select { |on| on.take(jobs) { |job, ok| [job, ok] } }).to eq([nil, false])
    end

    it 'sends' do
      expect(Ract.select { |on| on.put(jobs, 7) { :sent } }).to eq(:sent)
      expect(jobs.take).to eq(7)
    end

    it 'still accepts send, the first name of put' do
      expect(Ract.select { |on| on.send(jobs, 7) { :sent } }).to eq(:sent)
    end

    it 'does not mix the value :sent with a send' do
      jobs << :sent

      expect(Ract.select { |on| on.take(jobs) { |job| [:took, job] } }).to eq([:took, :sent])
    end

    it 'keeps the block of each case on the same chan' do
      full = chan(1)
      expect(Ract.select { |on| on.take(full) { :take } && on.put(full, 1) { :send } }).to eq(:send)
      expect(Ract.select { |on| on.take(full) { :take } && on.put(full, 1) { :send } }).to eq(:take)
    end

    it 'runs after and default' do
      expect(Ract.select { |on| on.take(jobs) && on.after(0.05) { :late } }).to eq(:late)
      expect(Ract.select { |on| on.take(jobs) && on.default { :empty } }).to eq(:empty)
    end

    it 'accepts cases without a block' do
      jobs << 1

      expect(Ract.select { |on| on.take(jobs) }).to be_nil
      expect(Ract.select { |on| on.put(jobs, 1) }).to be_nil
      expect(Ract.select { |on| on.take(done) && on.after(0) }).to be_nil
    end

    it 'accepts a method, with ok only when it asks for two arguments' do
      jobs << '12'

      expect(Ract.select { |on| on.take(jobs, &method(:Integer)) }).to eq(12)

      jobs << 1
      expect(Ract.select { |on| on.take(jobs, &->(job, ok) { [job, ok] }) }).to eq([1, true])
    end

    it 'lets the block return from the method' do
      jobs << 1
      reader = Object.new
      def reader.run(jobs) = Ract.select { |on| on.take(jobs) { return :returned } } && :not_reached

      expect(reader.run(jobs)).to eq(:returned)
    end
  end

  describe 'errors' do
    it 'raises on a send to a closed chan' do
      jobs.close

      expect { Ract.select([jobs, 1]) }.to raise_error(Ract::Closed, 'send on closed chan')
    end

    it 'raises when the chan closes during the wait' do
      ch = chan
      sender = Thread.new { Ract.select([ch, 1]) rescue $! }
      eventually? { sender.status == 'sleep' }
      ch.close

      expect(sender.value).to be_a(Ract::Closed)
    end

    it 'refuses a call without chans' do
      expect { Ract.select }.to raise_error(ArgumentError, 'select: pass at least one chan')
      expect { Ract.select { nil } }.to raise_error(ArgumentError, 'select: pass at least one chan')
    end

    it 'refuses what is not a chan' do
      expect { Ract.select(1) }.to raise_error(ArgumentError, 'select: expected a chan, got Integer')
    end
  end

  describe 'waiting' do
    it 'wakes up with the first value' do
      ch = chan
      selected = Thread.new { Ract.select(ch, done, after: 5) }
      eventually? { selected.status == 'sleep' }
      ch << :late

      expect(selected.value.value).to eq(:late)
    end

    it 'takes only one value, and leaves the other chans alone' do
      jobs << 1
      done << 2
      Ract.select(jobs, done)

      expect(jobs.len + done.len).to eq(1)
    end

    it 'does not take a value after it gave up' do
      ch = chan
      Ract.select(ch, after: 0.02)
      Thread.new { ch << :kept }

      expect(ch.take).to eq(:kept)
    end

    it 'does not take from a chan after another one won' do
      loser = chan
      selected = Thread.new { Ract.select(jobs, loser) }
      eventually? { selected.status == 'sleep' }
      jobs << 1
      selected.join
      Thread.new { loser << :kept }

      expect(loser.take).to eq(:kept)
    end

    it 'is fair: a busy chan does not hide the other' do
      40.times { |n| Thread.new { (n.even? ? jobs : done) << n } }
      eventually? { jobs.len == 5 && done.len == 5 }
      chans = 40.times.map { Ract.select(jobs, done).chan }

      expect([chans.first(20).uniq.size, chans.count(jobs)]).to eq([2, 20])
    end

    it 'connects two selects on a chan without a buffer' do
      200.times do
        ch = chan
        sender = Thread.new { Ract.select([ch, :hi], after: 5) }

        expect(Ract.select(ch, after: 5).value).to eq(:hi)
        expect(sender.value.value).to eq(:sent)
      end
    end

    it 'never loses nor repeats a value under timeouts' do
      ch = chan
      taker = Ract.go do
        found = []
        while Ract.select(ch, after: 1) in { value:, ok: true }
          found << value
        end

        found
      end
      sent = 300.times.reject { |n| Ract.select([ch, n], after: rand * 0.0005) == :timeout }
      ch.close

      expect(taker.value).to eq(sent)
    end
  end
end
