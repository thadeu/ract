# frozen_string_literal: true

# Plain Ruby, threads and Ract on the same work, each one in its own process.
#
#   ruby bench/compare.rb

$LOAD_PATH.unshift File.expand_path('../lib', __dir__)

require 'digest'
require 'json'
require 'open3'
require 'ract'
require 'tmpdir'

module Work
  LOG = '{"id":1,"user":{"name":"Ana","tags":["a","b"]},"total":12.5}'

  class Api
    include Ract::Async

    async def get(time) = Work.wait(time)
  end

  def self.waveform(path)
    samples = File.binread(path).unpack('s<*')

    samples.each_slice(samples.size / 160).map { |part| Math.sqrt(part.sum { |s| s * s } / part.size.to_f).round(3) }
  end

  def self.json(lines) = lines.times.sum { JSON.parse(LOG)['total'] }

  def self.digest(path) = Digest::SHA256.file(path).hexdigest

  def self.wait(time) = sleep(time)

  def self.tiny(number) = number * 2

  def self.prepare
    File.binwrite('song', Array.new(960_000) { |index| (Math.sin(index / 9.0) * 20_000).to_i }.pack('s<*'))
    File.binwrite('backup', 'ract' * 10_000_000)
  end
end

CASES = {
  waveform: ['16 waveforms, math in Ruby', :waveform, ['song'] * 16],
  json: ['JSON, 8 × 40,000 lines', :json, [40_000] * 8],
  digest: ['SHA256 of 8 files of 40 MB', :digest, ['backup'] * 8],
  wait: ['20 requests of 50 ms', :wait, [0.05] * 20],
  pool: ['400 jobs of 1 ms, 4 workers', :json, [900] * 400],
  tiny: ['2,000 tiny jobs', :tiny, [1] * 2_000],
}.freeze

def pool(work, items, queue, results, &start)
  workers = Array.new(4) { start.call(work, queue, results) }

  items.each { |item| queue << item }
  queue.close
  items.size.times { results.is_a?(Queue) ? results.pop : results.take }

  workers
end

def thread_worker(work, jobs, results)
  Thread.new do
    while (job = jobs.pop)
      results << Work.public_send(work, job)
    end
  end
end

def go_worker(work, jobs, results) = Ract.go { jobs.each { |job| results << Work.public_send(work, job) } }

def ruby(_, work, items) = items.each { |item| Work.public_send(work, item) }

def threads(name, work, items)
  return pool(work, items, Queue.new, Queue.new) { |*args| thread_worker(*args) } if name == :pool

  items.map { |item| Thread.new { Work.public_send(work, item) } }.each(&:value)
end

def ract(name, work, items)
  return Ract.all(items.map { |time| Work::Api.new.get(time) }) if name == :wait
  return pool(work, items, Ract.make(:chan, 8), Ract.make(:chan, 400)) { |*args| go_worker(*args) } if name == :pool

  Ract.all(items.map { |item| Ract.go { Work.public_send(work, item) } })
end

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)

def measure(mode, name)
  _, work, items = CASES.fetch(name)

  times = Array.new(6) do
    start = now
    send(mode, name, work, items)
    now - start
  end

  puts times.drop(1).sort[2]
end

def run(mode, name)
  output, status = Open3.capture2(RbConfig.ruby, '--yjit', "#{__dir__}/compare.rb", mode.to_s, name.to_s)
  abort "#{mode} #{name} failed" unless status.success?

  output.to_f
end

def label(time) = time < 10 ? "#{time.round(1)} ms" : "#{time.round} ms"

if ARGV.any?
  measure(*ARGV.map(&:to_sym))
else
  Dir.mktmpdir do |folder|
    Dir.chdir(folder)
    Work.prepare

    puts '| | Ruby | Threads | Ract |', '|---|---|---|---|'

    CASES.each do |name, (title, *)|
      puts "| #{title} | #{[:ruby, :threads, :ract].map { |mode| label(run(mode, name)) }.join(' | ')} |"
    end
  end
end
