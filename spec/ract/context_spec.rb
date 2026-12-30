# frozen_string_literal: true

RSpec.describe Ract::Context do
  def chan(size = 0) = Ract.make(:chan, size)

  let(:root) { Ract.context }

  describe 'cancel' do
    it 'closes done for everyone who waits' do
      context = root
      tasks = 4.times.map { Ract.go { context.done.receive } }
      context.cancel

      expect(Ract.all(tasks)).to all(eq([nil, false]))
    end

    it 'is seen at once by who canceled, and by the other Ractors' do
      context = root
      expect([context.canceled?, context.error, context.cause]).to eq([false, nil, nil])
      context.cancel

      expect([context.canceled?, Ract.go { context.canceled? }.value]).to eq([true, true])
      expect(context.error).to be_a(Ract::Canceled)
    end

    it 'keeps the first cause, as the cause of the error' do
      root.cancel(ArgumentError.new('bad file'))
      root.cancel(ArgumentError.new('later'))

      expect { root.check }.to raise_error(Ract::Canceled, 'context canceled') { |error|
        expect(error.cause).to be_a(ArgumentError).and have_attributes(message: 'bad file')
      }
      expect(root.cause.message).to eq('bad file')
    end

    it 'cancels even when the cause cannot be copied' do
      stub_const('FileError', Class.new(StandardError) { def initialize(text) = (@io = $stdout.class.new(1)) && super })
      root.cancel(FileError.new('closed'))

      expect(root.cause).to be_a(Ract::Error).and have_attributes(message: 'FileError: closed')
    end

    it 'ends in time even when the cause of its limit cannot be copied' do
      stub_const('FileError', Class.new(StandardError) { def initialize(text) = (@io = $stdout.class.new(1)) && super })
      context = Ract.context(timeout: 0.01, cause: FileError.new('slow disk'))

      expect { context.sleep(5) }.to raise_error(Ract::DeadlineExceeded)
      expect(context.cause).to be_a(Ract::Error).and have_attributes(message: 'FileError: slow disk')
    end

    it 'refuses a cause that is not an error' do
      expect { root.cancel('why') }.to raise_error(ArgumentError, 'context: the cause must be an error, got String')
    end

    it 'stops a loop that computes' do
      context = root
      ready = chan
      task = Ract.go do
        ready << true
        1.step { context.check }
      end
      ready.take
      context.cancel

      expect { task.value(timeout: 5) }.to raise_error(Ract::Canceled)
    end
  end

  describe 'time' do
    it 'ends at the timeout' do
      context = Ract.context(timeout: 0.1)
      time = seconds { context.done.receive }

      expect(time).to be_between(0.09, 1)
      expect(context.error).to be_a(Ract::DeadlineExceeded).and be_a(Ract::TimeoutError)
      expect(context.remaining).to eq(0)
    end

    it 'ends at the deadline' do
      deadline = Time.now + 0.1
      context = Ract.context(deadline:)

      expect(context.deadline).to be_within(0.01).of(deadline)
      expect(seconds { context.done.receive }).to be < 1
    end

    it 'has already ended with a time of 0 or less' do
      ended = [0, -1].map { |timeout| Ract.context(timeout:).tap { it.done.receive }.canceled? }

      expect(ended).to eq([true, true])
    end

    it 'says why, with a cause' do
      context = Ract.context(timeout: 0, cause: IOError.new('the bank is slow'))
      context.done.receive

      expect([context.error.class, context.cause.message]).to eq([Ract::DeadlineExceeded, 'the bank is slow'])
    end

    it 'is one limit for a whole loop, and not for each turn' do
      ticks = chan
      feeder = Ract.context
      Ract.go { 1.step { feeder.sleep(0.02).put(ticks, true) } }
      context = Ract.context(timeout: 0.2)

      expect(seconds { context.each(ticks) { nil } rescue nil }).to be_between(0.19, 1)
      feeder.cancel
    end

    it 'ends many contexts in their order' do
      order = chan(3)
      waits = [0.15, 0.05, 0.1].map do |timeout|
        context = Ract.context(timeout:)
        Thread.new { context.done.receive && (order << timeout) }
      end
      waits.each(&:join)

      expect(3.times.map { order.take }).to eq([0.05, 0.1, 0.15])
    end

    it 'forgets the time after a cancel' do
      context = Ract.context(timeout: 0.05).cancel
      sleep(0.1)

      expect(context.error).to be_a(Ract::Canceled)
    end

    it 'has no deadline without a time' do
      expect([root.deadline, root.remaining]).to eq([nil, nil])
    end

    it 'accepts a time that never comes, and stays in use' do
      contexts = [Float::INFINITY, 1e30].map { |timeout| Ract.context(timeout:) }

      expect(contexts.map(&:canceled?)).to eq([false, false])
      expect(contexts.first.deadline).to be_nil
      expect(contexts.each(&:cancel)).to all(be_canceled)
    end

    it 'refuses what is not a time' do
      ['5', Float::NAN, :soon].each do |timeout|
        expect { Ract.context(timeout:) }.to raise_error(ArgumentError, /the timeout must be a number of seconds/)
      end
      expect { Ract.context(deadline: 5) }.to raise_error(ArgumentError, /the deadline must be a Time, got Integer/)
    end

    it 'refuses options that do not go together' do
      expect { Ract.context(timeout: 1, deadline: Time.now) }.to raise_error(ArgumentError, /not both/)
      expect { Ract.context(cause: IOError.new) }.to raise_error(ArgumentError, /a cause needs/)
    end
  end

  describe 'with' do
    it 'stops with its parent, for the same cause' do
      child = root.with.with
      root.cancel(IOError.new('gone'))

      expect([child.error.class, child.cause.message]).to eq([Ract::Canceled, 'gone'])
    end

    it 'does not stop its parent or its siblings' do
      sibling = root.with
      root.with.cancel

      expect([root.canceled?, sibling.canceled?]).to eq([false, false])
    end

    it 'cannot outlive its parent' do
      parent = Ract.context(timeout: 0.05)
      child = parent.with(timeout: 60)

      expect(child.remaining).to be <= 0.05
      expect(seconds { child.done.receive }).to be < 1
      expect(child.error).to be_a(Ract::DeadlineExceeded).and have_attributes(message: /after 0.05s/)
    end

    it 'has already ended when the parent has' do
      expect(root.cancel.with(timeout: 5)).to be_canceled
    end

    it 'hears a cancel from above when nobody holds the one in the middle' do
      child = root.with.with
      4.times { GC.start }
      root.cancel

      expect(child).to be_canceled
    end

    it 'cancels at the end of the block, even after an error' do
      inside = nil
      value = root.with { |child| (inside = child) && :value }
      expect([value, inside.canceled?, root.canceled?]).to eq([:value, true, false])

      expect { Ract.context { |child| (inside = child) && raise('broken') } }.to raise_error('broken')
      expect(inside).to be_canceled
    end
  end

  describe 'detach' do
    it 'keeps the values and goes on' do
      detached = root.with(values: { user: 1 }, timeout: 60).detach
      root.cancel

      expect([detached[:user], detached.canceled?, detached.deadline]).to eq([1, false, nil])
    end

    it 'can add values and a limit of its own' do
      audit = root.with(values: { a: 1, b: 1 }).detach(values: { b: 2 }, timeout: 9)

      expect([audit[:a], audit[:b], audit.remaining]).to match([1, 2, be_within(0.1).of(9)])
    end
  end

  describe 'values' do
    it 'adds to the ones of the parent' do
      child = Ract.context(values: { user: 1, role: :guest }).with(values: { role: :admin })

      expect(Ract.go { [child[:user], child[:role], child[:other]] }.value).to eq([1, :admin, nil])
    end

    it 'refuses one that cannot be copied' do
      expect { Ract.context(values: { out: $stdout }) }.to raise_error(Ract::IsolationError, /cannot copy the values/)
    end
  end

  describe 'chans' do
    it 'takes, receives, sends and yields as they do' do
      ch = chan(3)
      root.put(ch, 1).put(ch, nil).put(ch, 3)
      expect(root.take(ch)).to eq(1)
      ch.close

      expect(root.each(ch).to_a).to eq([nil, 3])
      expect(root.receive(ch)).to eq([nil, false])
    end

    it 'stops the ones that wait' do
      full = chan
      works = [-> { root.take(chan) }, -> { root.put(full, 1) }, -> { root.sleep(60) },
               -> { root.each(chan) { nil } },]
      threads = works.map { |work| Thread.new { work.call rescue $! } }
      threads.each { |thread| eventually? { thread.status == 'sleep' } }
      root.cancel

      expect(threads.map { it.value.class }).to all(eq(Ract::Canceled))
    end

    it 'prefers the end to a value that is ready' do
      ch = chan(20)
      20.times { ch << it }
      root.cancel
      20.times { root.take(ch) rescue nil }

      expect(ch.len).to eq(20)
    end

    it 'frees the producers when the consumer leaves' do
      ch = chan
      tasks = Ract.context do |context|
        started = 3.times.map { Ract.go { 1.step { |n| context.put(ch, n) } } }
        3.times { ch.take }
        started
      end

      tasks.each { |task| expect { task.value(timeout: 5) }.to raise_error(Ract::Canceled) }
    end

    it 'works in a select' do
      jobs = chan
      root.cancel
      found = case Ract.select(jobs, root.done)
              in { chan: ^(root.done), ok: false } then :done
              end

      expect(found).to eq(:done)
    end

    it 'lets nobody else use done' do
      expect { root.done << 1 }.to raise_error(Ract::Error, /only the context/)
      expect { root.done.close }.to raise_error(Ract::Error, /call cancel/)
      expect { Ract.select([root.done, 1]) }.to raise_error(ArgumentError, /only the context/)
    end
  end

  describe 'on_cancel' do
    it 'runs the block at the end' do
      ran = chan(1)
      root.on_cancel { ran << true }
      root.cancel

      expect(ran.take).to be(true)
    end

    it 'runs the block at once when it already ended' do
      ran = chan(1)
      root.cancel.on_cancel { ran << true }

      expect(ran.take).to be(true)
    end

    it 'can be stopped, once' do
      ran = chan(1)
      hook = root.on_cancel { ran << true }

      expect([hook.stop, hook.stop]).to eq([true, false])
      root.cancel
      sleep(0.05)
      expect(ran.len).to eq(0)
    end

    it 'cannot be stopped after it ran' do
      hook = root.on_cancel { nil }
      root.cancel

      expect(hook.wait.stop).to be(false)
    end
  end

  it 'stops something else in its own way' do
    reader, writer = IO.pipe
    context = Ract.context(timeout: 0.05)
    hook = context.on_cancel { writer.close }

    expect(reader.read).to eq('')
    expect(hook.wait.stop).to be(false)
  ensure
    reader.close
  end

  it 'explains a context made before a fork' do
    output = Script.run(<<~RUBY)
      context = Ract.context
      context.check
      Process.wait(fork { begin; context.check; rescue Ract::Error => e; print e.message; end })
    RUBY

    expect(output).to include('made before a fork')
  end

  it 'still knows that it ended when a thread is interrupted as it hears why' do
    output = Script.run(<<~RUBY)
      Killed = Class.new(Exception)

      # Interrupts the thread right after the port gave the reason
      Ractor::Port.prepend(Module.new do
        def receive(timeout: nil)
          super.tap do |found|
            target = Thread.current
            Thread.new { target.raise(Killed) }.join if timeout == 0 && found
          end
        end
      end)

      context = Ract.context
      context.check
      context.cancel

      begin
        context.canceled?
      rescue Killed
        print 'interrupted, '
      end

      print context.canceled?
    RUBY

    expect(output).to eq('interrupted, true')
  end

  it 'can be canceled by a signal' do
    output = Script.run(<<~RUBY)
      context = Ract.context
      trap('TERM') { Thread.new { context.cancel(SignalException.new('TERM')) } }
      Process.kill('TERM', Process.pid)
      context.done.receive
      print context.cause.message
    RUBY

    expect(output).to eq('SIGTERM')
  end

  it 'says why before it closes done, also to the ones below' do
    server = Ract::Broker::Server.new
    port = Ractor::Port.new
    ask = ->(action, *args) { server.__send__(action, port, *args) && nil }
    3.times { ask.call(:make_chan, 0) }
    ask.call(:make_context, 1, nil, nil, nil)
    ask.call(:make_context, 2, 1, nil, nil)
    ask.call(:watch, 2)
    ask.call(:select, [[:take, 1]], true)
    6.times { port.receive }
    ask.call(:cancel_context, 1, nil)

    expect(2.times.map { port.receive }).to eq([[:canceled, nil], [0, nil, false]])
  end

  it 'survives a very deep one' do
    deepest = root.with
    12_000.times { deepest = deepest.with }
    root.cancel

    expect(deepest).to be_canceled
  end

  it 'leaves nothing in the broker' do
    server = Ract::Broker::Server.new
    ask = ->(action, *args) { server.__send__(action, Ractor::Port.new, *args) }
    2.times { ask.call(:make_chan, 0) }
    ask.call(:make_context, 1, nil, 600, nil)
    ask.call(:make_context, 2, 1, 60, nil)
    contexts, timers = [:@contexts, :@timers].map { server.instance_variable_get(it) }

    expect { ask.call(:cancel_context, 2, nil) }.to change { contexts[1].children.size }.from(1).to(0)
    expect { ask.call(:free, 1) }.to change { timers.pause(0) }.from(600).to(nil)
    expect { ask.call(:free, 2) }.to change(contexts, :size).from(1).to(0)
  end

  it 'says what it is' do
    expect(root.inspect).to match(/\A#<Ract::Context \d+>\z/)
  end
end
