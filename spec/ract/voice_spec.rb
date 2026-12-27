# frozen_string_literal: true

require 'socket'

RSpec.describe 'a voice server' do
  let(:text) { 'Good morning! The wind comes from the north. We leave at noon. Are you ready?' }
  let(:whole) { Voice.sentences(text).map { |sentence| Voice.say(sentence) } }

  def closed_gate = Ract.make(:chan, 20)

  it 'gives the parts in the order of the text, equal to the ones made one by one' do
    voice = Voice.new(cores: 4)

    expect(collect(voice.stream(text).parts)).to eq(whole)
  end

  it 'gives the same sound with one core' do
    expect(collect(Voice.new(cores: 1).stream(text).parts)).to eq(whole)
  end

  it 'gives the first part while the others are not made yet' do
    gate = closed_gate
    stream = Voice.new(cores: 1, gate:).stream(text)
    gate << 1

    expect(stream.parts.take).to eq(whole.first)
    expect(Ract.select(stream.parts, after: 0.1)).to eq(:timeout)

    3.times { gate << 1 }
    expect(collect(stream.parts)).to eq(whole.drop(1))
    expect(stream.work.value).to eq(4)
  end

  it 'keeps loud sound under the limit' do
    samples = Voice.new(gain: 9.0).stream(text).parts.each.to_a.join.unpack('s<*')

    expect(samples.max).to be_between(0.9 * 32_767, 0.971 * 32_767)
    expect(samples.min).to be >= -0.971 * 32_767
  end

  it 'gives nothing for an empty text' do
    stream = Voice.new.stream('  ')

    expect([collect(stream.parts), stream.work.value]).to eq([[], 0])
  end

  describe 'the turns' do
    it 'refuses one listener more at once, and takes one after another ends' do
      gate = closed_gate
      voice = Voice.new(listeners: 2, gate:)
      first, second = Array.new(2) { voice.stream('Hello.') }

      expect(seconds { expect { voice.stream('Hello.') }.to raise_error(Voice::Busy) }).to be < 0.5

      2.times { gate << 1 }
      [first, second].each { |stream| collect(stream.parts) }

      expect(eventually? { voice.active.zero? }).to be(true)
      expect { voice.stream('Hello.') }.not_to raise_error
    end

    it 'never passes the limit when many come together' do
      gate = closed_gate
      voice = Voice.new(listeners: 3, gate:)

      answers = Array.new(12) do
        Thread.new do
          voice.stream('Hello.') && :taken
        rescue Voice::Busy
          :busy
        end
      end

      expect(answers.map(&:value).tally).to eq(taken: 3, busy: 9)
    end
  end

  describe 'a sentence that fails' do
    it 'raises before the first part, so the caller can still answer with an error' do
      stream = Voice.new.stream('# broken. Never heard.')

      expect(stream.parts.receive).to eq([nil, false])
      expect { stream.work.value }.to raise_error(ArgumentError, /cannot say #/)
    end

    it 'keeps the parts before it, and gives the turn back' do
      voice = Voice.new
      stream = voice.stream('It starts well. # breaks here. Never heard.')

      expect(collect(stream.parts)).to eq([Voice.say('It starts well.')])
      expect { stream.work.value }.to raise_error(ArgumentError)
      expect(voice.active).to eq(0)
    end
  end

  describe 'a listener that goes away' do
    it 'stops the work that waits for the listener' do
      voice = Voice.new
      stream = voice.stream(text)
      stream.parts.take
      stream.stop.close

      expect(stream.work.value).to be < 4
      expect(voice.active).to eq(0)
    end

    it 'stops the sentences that wait for the engine' do
      voice = Voice.new(gate: closed_gate)
      stream = voice.stream(text)
      stream.stop.close

      expect(stream.work.value(timeout: 5)).to eq(0)
      expect(voice.active).to eq(0)
    end
  end

  describe 'over a real connection' do
    def serve(voice)
      server = TCPServer.new('127.0.0.1', 0)

      Thread.new do
        loop { Thread.new(server.accept) { |client| answer(voice, client) } }
      end

      server.addr[1]
    end

    def answer(voice, client)
      stream = voice.stream(client.gets.chomp)

      stream.parts.each { |part| client.write([part.bytesize].pack('N'), part) }
    rescue Errno::EPIPE, Errno::ECONNRESET
      stream.stop.close
    ensure
      client.close
    end

    def ask(port, text) = TCPSocket.new('127.0.0.1', port).tap { |socket| socket.puts(text) }

    def part(socket) = socket.read(socket.read(4).unpack1('N'))

    it 'sends each part as soon as it is ready' do
      gate = closed_gate
      socket = ask(serve(Voice.new(cores: 1, gate:)), text)
      gate << 1

      expect(part(socket)).to eq(whole.first)
      expect(socket.wait_readable(0.1)).to be_nil

      3.times { gate << 1 }
      expect(Array.new(3) { part(socket) }).to eq(whole.drop(1))
      expect(socket.read).to eq('')
    end

    it 'serves two listeners at the same time, without mixing them' do
      port = serve(Voice.new)
      texts = ['One. Two. Three.', 'Four. Five. Six.']
      sockets = texts.map { |line| ask(port, line) }

      sounds = sockets.map { |socket| Array.new(3) { part(socket) } }

      expect(sounds).to eq(texts.map { |line| Voice.sentences(line).map { Voice.say(it) } })
    end

    it 'gives the turn back when the connection falls' do
      voice = Voice.new(listeners: 1)
      socket = ask(serve(voice), 'A sentence for a listener who leaves. ' * 60)
      part(socket)
      socket.close

      expect(eventually? { voice.active.zero? }).to be(true)
    end
  end
end
