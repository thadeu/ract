# frozen_string_literal: true

require 'socket'
require 'tmpdir'

RSpec.describe 'a media library' do
  around { |example| Dir.mktmpdir { |folder| (@folder = folder) && example.run } }

  let(:media) { Media.new(@folder) }

  def song(seed) = Array.new(8_000) { |index| (Math.sin(index / 9.0) * (index + (seed * 500))).to_i }

  def write(name, samples) = File.binwrite(media.path(name, :pcm), samples.pack('s<*'))

  def peaks(name) = JSON.parse(File.read(media.path(name, :json)))

  def runs = File.readlines(media.path('runs', :log), chomp: true)

  it 'makes the waveform and the audio of each song, equal to the ones made one by one' do
    songs = (1..6).to_h { |number| ["song#{number}", song(number)] }
    songs.each { |name, samples| write(name, samples) }

    expect(media.prepare(songs.keys)).to eq(ready: songs.keys)
    expect(songs.keys.map { peaks(it) }).to eq(songs.values.map { Media.peaks(it) })
    expect(songs.keys.map { File.binread(media.path(it, :audio)) }).to eq(songs.values.map { it.pack('s<*') })
  end

  it 'marks the songs that fail, with the reason, and makes the others' do
    write('good', song(1))
    write('empty', [])
    write('last', song(2))

    expect(media.prepare(['good', 'empty', 'lost', 'last'])).to eq(ready: ['good', 'last'], failed: ['empty', 'lost'])
    expect(File.read(media.path('empty', :failed))).to eq('empty song')
    expect(File.read(media.path('lost', :failed))).to match(/No such file/)
    expect(File.exist?(media.path('good', :failed))).to be(false)
  end

  it 'works on two songs at most' do
    names = (1..6).map { |number| "song#{number}" }
    names.each { |name| write(name, song(1)) }
    media.prepare(names)

    running = 0
    counts = runs.filter_map { |line| running += { '+' => 1, '-' => -1 }.fetch(line, 0) }

    expect([counts.max, counts.last]).to eq([2, 0])
  end

  it 'gives the place back after a failure' do
    names = (1..5).map { |number| "lost#{number}" }

    expect(media.prepare(names)).to eq(failed: names)
  end

  it 'tells the progress, one message for each song' do
    names = ['one', 'two', 'three']
    names.first(2).each { |name| write(name, song(1)) }
    progress = Ract.make(:chan, 10)

    media.prepare(names, progress:)
    progress.close

    expect(collect(progress)).to match_array(names)
  end

  it 'makes a waveform once when many ask for it together' do
    write('hit', song(1))
    lock = Ract.make(:chan, 1)

    states = Ract.all(Array.new(6) { media.waveform_once('hit', lock) })

    expect(states.tally).to eq(made: 1, found: 5)
    expect(runs).to eq(['hit'])
  end

  describe 'with the songs on another server' do
    def serve(songs)
      server = TCPServer.new('127.0.0.1', 0)

      Thread.new do
        loop { Thread.new(server.accept) { |client| answer(client, songs) } }
      end

      "http://127.0.0.1:#{server.addr[1]}"
    end

    def answer(client, songs)
      name = client.gets[%r{/(\w+)}, 1]
      nil until client.gets == "\r\n"

      body = songs[name]&.pack('s<*')
      client.write("HTTP/1.1 #{body ? 200 : 404} Any\r\nContent-Length: #{body.to_s.bytesize}\r\n\r\n", body.to_s)
    ensure
      client.close
    end

    it 'downloads and prepares at the same time, and tells what is missing' do
      songs = { 'a' => song(1), 'b' => song(2), 'silent' => [] }
      host = serve(songs)
      closed = TCPServer.open('127.0.0.1', 0) { |server| server.addr[1] }
      urls = ['a', 'b', 'silent', 'gone'].to_h { |name| [name, "#{host}/#{name}"] }

      expect(media.sync({ **urls, 'off' => "http://127.0.0.1:#{closed}/off" })).to eq(
        downloads: { 'a' => :ok, 'b' => :ok, 'silent' => :ok, 'gone' => :missing, 'off' => :offline },
        songs: { 'a' => :ready, 'b' => :ready, 'silent' => :failed }
      )
      expect(peaks('b')).to eq(Media.peaks(songs['b']))
    end
  end
end
