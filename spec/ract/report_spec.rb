# frozen_string_literal: true

RSpec.describe 'an error that nobody waits for' do
  it 'goes to stderr, with the class, the message and the line' do
    output = Script.run("Ract.go { raise IOError, 'disk full' }; sleep 0.3; puts 'still here'")

    expect(output).to match(/Ract: a task ended with an error\n-e:1:in .*disk full \(IOError\)/)
    expect(output).to include('still here')
  end

  it 'shows why a chan never gets its value' do
    output = Script.run(<<~RUBY)
      results = Ract.make(:chan)
      Ract.go { results << Integer('ten') }

      case Ract.select(results, after: 0.3)
      in :timeout then puts 'no result'
      end
    RUBY

    expect(output).to include('invalid value for Integer(): "ten" (ArgumentError)', 'no result')
  end

  it 'is seen in async def and in a wait group too' do
    output = Script.run(<<~RUBY)
      include Ract::Async
      async def rates = raise('no rates')

      rates
      Ract.make(:wait_group).go { raise 'no group' }
      sleep 0.3
    RUBY

    expect(output).to include('no rates (RuntimeError)', 'no group (RuntimeError)')
  end

  it 'is quiet when the Ruby switch is off' do
    output = Script.run("Thread.report_on_exception = false; Ract.go { raise 'boom' }; sleep 0.3; puts 'end'")

    expect(output).to eq("end\n")
  end

  it 'is quiet when the work ends well, and for exit' do
    output = Script.run('Ract.go { 1 }.value; Ract.go { exit }; sleep 0.3')

    expect(output).to eq('')
  end

  it 'is quiet when the work was told to stop, but not when it was too slow' do
    output = Script.run(<<~RUBY)
      { left: Ract.context, slow: Ract.context(timeout: 0.05) }.each do |name, ctx|
        task = Ract.go { ctx.sleep(60) }
        ctx.cancel if name == :left
        task.value rescue puts "\#{name}: \#{$!.class}"
      end
    RUBY

    expect(output).to include('left: Ract::Canceled', 'slow: Ract::DeadlineExceeded')
    expect(output.scan(/ended with an error\n.*(Ract::\w+)/)).to eq([['Ract::DeadlineExceeded']])
  end
end
