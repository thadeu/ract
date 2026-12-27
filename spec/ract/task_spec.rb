# frozen_string_literal: true

RSpec.describe Ract::Task do
  starters = {
    'go' => ->(work) { Ract.go(&work) },
    'async' => ->(work) { Ract.background(&work) },
  }

  works = {
    value: proc { 'done' },
    error: proc { raise ArgumentError, 'bad price' },
    slow: proc { sleep(0.3) && :late },
    fatal: proc { raise NotImplementedError, 'later' },
  }

  starters.each do |name, start|
    describe "of #{name}" do
      it 'gives the same value each time' do
        task = start.call(works[:value])

        expect([task.value, task.value]).to eq(['done', 'done'])
      end

      it 'gives the value to many threads' do
        task = start.call(works[:slow])

        expect(4.times.map { Thread.new { task.value } }.map(&:value)).to all(eq(:late))
      end

      it 'raises the original error each time' do
        task = start.call(works[:error])

        2.times { expect { task.value }.to raise_error(ArgumentError, 'bad price') }
      end

      it 'keeps the line of the error' do
        task = start.call(works[:error])

        expect { task.value }.to(raise_error do |error|
          expect(error.backtrace.first).to include(File.basename(__FILE__))
        end)
      end

      it 'raises errors that are not StandardError' do
        task = start.call(works[:fatal])

        expect { task.value }.to raise_error(NotImplementedError, 'later')
      end

      it 'does not print an error that the caller will see' do
        expect { start.call(works[:error]).value rescue nil }.not_to output.to_stderr_from_any_process
      end

      it 'raises on timeout, and still gives the value later' do
        task = start.call(works[:slow])

        expect { task.value(timeout: 0.05) }.to raise_error(Ract::TimeoutError, /0\.05s/)
        expect(task.value).to eq(:late)
      end

      it 'gives a value that is ready with a timeout of 0' do
        task = start.call(works[:value])
        task.value

        expect(task.value(timeout: 0)).to eq('done')
      end

      it 'gives the value before the timeout' do
        expect(start.call(works[:slow]).value(timeout: 5)).to eq(:late)
      end

      it 'says what it is' do
        expect(start.call(works[:value]).inspect).to eq("#<Ract::Task #{name}>")
      end
    end
  end
end
