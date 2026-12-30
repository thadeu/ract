# frozen_string_literal: true

require 'digest'
require 'ripper'

# What keeps Ract usable in every Ractor. A constant that is not frozen, or state in a class, works in the main
# Ractor and fails only inside a go.
RSpec.describe 'Ractor safety' do
  # Digest is a C extension that says it is safe for Ractors. Ripper does not say it.
  describe 'native code' do
    let(:texts) { Array.new(8) { |index| index.to_s * 100_000 } }
    let(:digests) { texts.map { |text| Digest::SHA256.hexdigest(text) } }

    it 'runs in a go, outside the main Ractor' do
      tasks = texts.map { |text| Ract.go { [Digest::SHA256.hexdigest(text), Ractor.main?] } }

      expect(Ract.all(tasks)).to eq(digests.map { |digest| [digest, false] })
    end

    it 'runs in many Ractors that are alive at the same time' do
      ready = Ract.make(:chan)
      start = Ract.make(:chan)

      tasks = texts.first(4).map do |text|
        Ract.go do
          ready << true
          start.take

          [Digest::SHA256.hexdigest(text), Ractor.current.object_id]
        end
      end

      4.times { ready.take }
      start.close
      found, ractors = Ract.all(tasks).transpose

      expect(found).to eq(digests.first(4))
      expect(ractors.uniq.size).to eq(4)
    end

    it 'runs in workers with chans and a wait group' do
      jobs = Ract.make(:chan, 2)
      done = Ract.make(:chan, texts.size)
      wg = Ract.make(:wait_group)

      4.times { wg.go { jobs.each { |index, text| done << [index, Digest::SHA256.hexdigest(text)] } } }
      texts.each_with_index { |text, index| jobs << [index, text] }
      jobs.close
      wg.wait
      done.close

      expect(collect(done).sort.map(&:last)).to eq(digests)
    end

    it 'gives the error of an extension that is not safe' do
      expect { Ract.go { Ripper.sexp('1') }.value }.to raise_error(Ractor::UnsafeError)
    end

    it 'gives that error in a wait group too, and does not wait forever' do
      wg = Ract.make(:wait_group)
      wg.go { Ripper.sexp('1') }

      expect { wg.wait }.to raise_error(Ractor::UnsafeError)
    end

    it 'goes on after an extension that is not safe' do
      Ract.go { Ripper.sexp('1') }.value rescue nil

      expect(Ract.go { Digest::SHA256.hexdigest('a') }.value).to eq(Digest::SHA256.hexdigest('a'))
    end
  end

  describe 'every word of Ract, inside a go' do
    it 'go, all and take' do
      task = Ract.go { [Ract.all(Ract.go { 1 }, Ract.go { 2 }), Ract.take(Ract.go { 3 }, timeout: 5)] }

      expect(task.value).to eq([[1, 2], [3]])
    end

    it 'chans: make, send, take, receive, each, len, cap and close' do
      task = Ract.go do
        chan = Ract.make(:chan, 3)
        3.times { |number| chan << number }
        chan.close

        [chan.len, chan.cap, chan.take, chan.receive, chan.each.to_a]
      end

      expect(task.value).to eq([3, 3, 0, [1, true], [2]])
    end

    it 'wait groups: go, add, done and wait' do
      task = Ract.go do
        chan = Ract.make(:chan, 1)
        wg = Ract.make(:wait_group)
        wg.add
        wg.go { chan << :ran }
        wg.done
        wg.wait

        chan.take
      end

      expect(task.value).to eq(:ran)
    end

    it 'select, in its two forms' do
      task = Ract.go do
        chan = Ract.make(:chan, 1)

        sent = Ract.select([chan, 1])
        taken = Ract.select { |on| on.take(chan) { |value| value } }
        empty = Ract.select(chan, default: true)
        late = Ract.select { |on| on.take(chan) && on.after(0.01) { :late } }

        [sent.value, taken, empty, late]
      end

      expect(task.value).to eq([:sent, 1, :default, :late])
    end

    it 'contexts: values, a child, cancel, a time limit and on_cancel' do
      task = Ract.go do
        chan = Ract.make(:chan, 1)
        ctx = Ract.context(values: { id: 7 })
        child = ctx.with(timeout: 60)
        hook = ctx.on_cancel { chan << :stopped }
        ctx.cancel
        hook.wait

        late = Ract.context(timeout: 0.01) { |short| short.sleep(60) rescue $!.class }

        [child[:id], child.error.class, chan.take, late]
      end

      expect(task.value).to eq([7, Ract::Canceled, :stopped, Ract::DeadlineExceeded])
    end

    it 'defer' do
      stub_const('Closer', Class.new do
        include Ract::Async

        def run(chan)
          go do
            defer { chan << :closed }

            :done
          end
        end
      end)
      chan = Ract.make(:chan, 1)

      expect([Closer.new.run(chan).value, chan.take]).to eq([:done, :closed])
    end

    # The name `perform` also reads the list of job classes.
    it 'async def, in a class made there' do
      stub_const('Maker', Module.new do
        def self.report
          Class.new do
            include Ract::Async

            async def perform(value) = value * 2
          end
        end
      end)
      task = Ract.go { Maker.report.new.perform(4).value }

      expect(task.value).to eq(8)
    end
  end

  it 'makes chans, wait groups and contexts that every Ractor can share' do
    made = [Ract.make(:chan), Ract.make(:wait_group), Ract.context]

    expect(made).to all(satisfy { |object| Ractor.shareable?(object) })
  end

  # Only the main Ractor starts the broker, so its lock is never read from another one.
  # Ruby does not list private constants: the examples above read those.
  it 'keeps no constant that other Ractors cannot read' do
    modules = ObjectSpace.each_object(Module).select { |mod| mod.name&.match?(/\ARact(::|\z)/) }
    names = modules.flat_map { |mod| mod.constants(false).map { |name| "#{mod}::#{name}" } }

    expect(names.reject { |name| Ractor.shareable?(Object.const_get(name)) }).to eq(['Ract::Broker::LOCK'])
  end
end
