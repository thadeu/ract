# frozen_string_literal: true

require 'rails'
require 'action_cable'
require 'action_cable/subscription_adapter/test'

RSpec.describe 'Action Cable' do
  before do
    stub_const('Lines', Module.new { def self.count(text) = text.lines.size })
    stub_const('Import', import)

    ActionCable.server.config.cable = { 'adapter' => 'test' }
    ActionCable.server.config.logger = Logger.new(nil)
    ActionCable.server.pubsub.clear
  end

  let(:import) do
    Class.new do
      include Ract::Async

      def initialize(id) = @id = id

      def run(files)
        counts = Ract.make(:chan, 100)
        screen = show(counts, files.size)

        Ract.all(files.map { |file| go { counts << Lines.count(file) } })
        counts.close
        screen.value
      end

      async def show(counts, total)
        done = 0

        counts.each do
          done += 1
          next if counts.len.positive?

          ActionCable.server.broadcast("import_#{@id}", { done:, total: })
        end
      end
    end
  end

  def messages = ActionCable.server.pubsub.broadcasts('import_7').map { |message| JSON.parse(message) }

  it 'shows the progress of the go blocks on the screen, in order' do
    Import.new(7).run(Array.new(20) { "a\nb\n" })

    expect(messages.last).to eq('done' => 20, 'total' => 20)
    expect(messages.map { |message| message['done'] }).to eq(messages.map { |message| message['done'] }.sort.uniq)
  end

  it 'sends one message for many updates that wait together' do
    counts = Ract.make(:chan, 100)
    50.times { counts << 1 }
    counts.close
    Import.new(7).show(counts, 50).value

    expect(messages).to eq([{ 'done' => 50, 'total' => 50 }])
  end

  it 'does not broadcast from inside go' do
    task = Ract.go { ActionCable.server.broadcast('import_7', 1) }

    expect { task.value }.to raise_error(Ractor::IsolationError)
  end
end
