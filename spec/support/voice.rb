# frozen_string_literal: true

# A voice server in small. Each sentence becomes sound (PCM, 16 bits) in parallel, and the parts go out in order.
class Voice
  include Ract::Async

  class Busy < StandardError
  end
  Stream = Struct.new(:parts, :stop, :work)

  SENTENCE_END = /(?<=[.!?])\s+/
  RATE = 24_000
  THRESHOLD = 0.7
  ROOM = 0.27

  def self.sentences(text) = text.strip.split(SENTENCE_END)

  def self.say(sentence, gain = 1.0)
    raise ArgumentError, "cannot say #{sentence}" if sentence.include?('#')

    step = 2 * Math::PI * (200 + sentence.sum) / RATE
    sound = Array.new(sentence.size * 100) { |index| level(gain * Math.sin(index * step)) }

    sound.map { |sample| (sample * 32_767).to_i }.pack('s<*')
  end

  # Loud sound bends before the limit, and is never cut.
  def self.level(sample)
    over = sample.abs - THRESHOLD
    return sample unless over.positive?

    (THRESHOLD + (ROOM * Math.tanh(over / ROOM))) * (sample <=> 0)
  end

  # With a gate, the engine makes one sentence for each value in it.
  def initialize(listeners: 2, cores: 2, gain: 1.0, gate: nil)
    @turns = Ract.make(:chan, listeners)
    @cores = cores
    @gain = gain
    @gate = gate
  end

  def active = @turns.len

  def stream(text)
    take_turn
    parts = Ract.make(:chan)
    stop = Ract.make(:chan)

    Stream.new(parts, stop, go { speak(text, parts, stop) })
  end

  private

  def take_turn
    Ract.select do |on|
      on.send(@turns, true) { nil }
      on.default { raise Busy, 'every voice is taken' }
    end
  end

  def speak(text, parts, stop)
    defer { @turns.take }
    defer { parts.close }

    sounds = make_all(Voice.sentences(text), stop)
    sounds.count { |sound| send_part(parts, sound.take, stop) }
  end

  # The workers take the sentences in order, so the first one is never behind the others.
  def make_all(sentences, stop)
    jobs = Ract.make(:chan, sentences.size)
    sounds = sentences.map { Ract.make(:chan, 1) }

    sentences.zip(sounds) { |job| jobs << job }
    jobs.close

    @cores.times { go { jobs.each { |sentence, sound| sound << make(sentence, stop) } } }
    sounds
  end

  def make(sentence, stop)
    return if @gate && !opened?(stop)

    Voice.say(sentence, @gain)
  rescue ArgumentError => e
    e
  end

  def opened?(stop)
    case Ract.select(stop, @gate)
    in [^stop, _]  then false
    in [^@gate, _] then true
    end
  end

  def send_part(parts, sound, stop)
    raise sound if sound.is_a?(Exception)
    return false unless sound

    case Ract.select(stop, [parts, sound])
    in [^stop, _]      then false
    in [^parts, :sent] then true
    end
  end
end
