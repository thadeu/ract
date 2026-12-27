# frozen_string_literal: true

require 'json'
require 'net/http'
require 'open3'

# A media library in small: it downloads songs, and makes the waveform and the audio copy of each one with a command.
class Media
  include Ract::Async

  BARS = 16

  # The loudness of each part of the song: 1.0 is the loudest.
  def self.peaks(samples)
    size = (samples.size / BARS.to_f).ceil
    loud = samples.each_slice(size).map { |part| Math.sqrt(part.sum { it * it } / part.size.to_f) }

    loud.map { |value| (value / loud.max).round(3) }
  end

  def initialize(folder, at_once: 2)
    @folder = folder
    @slots = Ract.make(:chan, at_once)
  end

  def path(name, kind) = "#{@folder}/#{name}.#{kind}"

  # Every song, a few at the same time. One that fails does not stop the others.
  def prepare(names, progress: nil)
    states = Ract.all(names.map { |name| go { prepare_one(name, progress) } })

    names.zip(states).group_by(&:last).transform_values { |pairs| pairs.map(&:first) }
  end

  # Two listeners can press play on the same song: only the first one makes the waveform.
  def waveform_once(name, lock)
    go do
      lock << true
      defer { lock.take }

      File.exist?(path(name, :json)) ? :found : waveform(name) && :made
    end
  end

  # The downloads feed the parallel work, song by song.
  def sync(urls)
    ready = Ract.make(:chan, urls.size)
    workers = Array.new(2) { go { ready.each.map { |name| [name, prepare_one(name, nil)] } } }

    states = Ract.all(urls.map { |name, url| download(name, url, ready) })
    ready.close

    { downloads: urls.keys.zip(states).to_h, songs: workers.flat_map(&:value).to_h }
  end

  private

  async def download(name, url, ready)
    answer = Net::HTTP.get_response(URI(url))
    return :missing unless answer.is_a?(Net::HTTPSuccess)

    File.binwrite(path(name, :pcm), answer.body)
    ready << name
    :ok
  rescue SystemCallError, IOError
    :offline
  end

  def prepare_one(name, progress)
    @slots << true
    defer { @slots.take }

    note('+')
    defer { note('-') }

    [go { waveform(name) }, go { copy(name) }].each(&:value)
    :ready
  rescue IOError => e
    File.write(path(name, :failed), e.message)
    :failed
  ensure
    progress&.<<(name)
  end

  def waveform(name)
    samples = run('cat', path(name, :pcm)).unpack('s<*')
    raise IOError, 'empty song' if samples.empty?

    note(name)
    File.write(path(name, :json), JSON.generate(Media.peaks(samples)))
  end

  def note(text) = File.write(path('runs', :log), "#{text}\n", mode: 'a')

  def copy(name) = run('cp', path(name, :pcm), path(name, :audio))

  def run(*)
    output, error, status = Open3.capture3(*, binmode: true)
    raise IOError, error.lines.last.strip unless status.success?

    output
  end
end
