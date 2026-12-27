# frozen_string_literal: true

RSpec.describe 'the process' do
  it 'refuses an unknown name in make' do
    expect { Ract.make(:mutex) }.to raise_error(ArgumentError, 'make: use :chan or :wait_group, not :mutex')
  end

  it 'has a version for each error under Ract::Error' do
    expect([Ract::Closed, Ract::IsolationError, Ract::TimeoutError]).to all(be < Ract::Error)
  end

  it 'leaves in silence with work still running' do
    output = Script.run(<<~RUBY)
      wg = Ract.make(:wait_group)
      wg.go { sleep 5 }
      Ract.go { Ract.make(:chan).take }
      Ract.background { sleep 5 }
      puts 'end'
    RUBY

    expect(output).to eq("end\n")
  end

  it 'works in a new process after a fork' do
    output = Script.run(<<~RUBY)
      Ract.make(:chan)
      pid = fork do
        ch = Ract.make(:chan)
        Ract.go { ch << 1 }
        print ch.take
      end
      Process.wait(pid)
      print Ract.go { 2 }.value
    RUBY

    expect(output).to eq('12')
  end

  it 'explains a chan made before the fork' do
    output = Script.run(<<~RUBY)
      ch = Ract.make(:chan, 1)
      Process.wait(fork { begin; ch << 1; rescue Ract::Error => e; print e.message; end })
    RUBY

    expect(output).to eq('this chan or wait group was made before a fork. Make it in the new process')
  end

  it 'explains a make in a Ractor before Ract started' do
    output = Script.run(<<~RUBY)
      print Ractor.new { Ract.make(:chan) rescue $!.message }.value
    RUBY

    expect(output).to eq('start Ract in the main Ractor first: call Ract.make or go there')
  end

  it 'frees the chans and wait groups that nobody uses' do
    output = Script.run(<<~RUBY)
      freed = Ract::Broker.method(:release).to_proc
      count = 0
      Ract::Broker.define_singleton_method(:release) do |broker, id|
        work = freed.call(broker, id)
        proc { count += 1; work.call }
      end

      def make = 200.times { Ract.make(:chan); Ract.make(:wait_group) }
      make
      4.times { GC.start }

      ch = Ract.make(:chan, 1)
      ch << :alive
      print count > 300, ch.take
    RUBY

    expect(output).to eq('truealive')
  end

  it 'works at the top level of a script' do
    output = Script.run(<<~RUBY)
      include Ract::Async
      def double(value) = value * 2
      async def triple(value) = value * 3
      print Ract.all(go { double(2) }, triple(2))
    RUBY

    expect(output).to eq('[4, 6]')
  end
end
