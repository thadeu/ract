# frozen_string_literal: true

# Reads 8 JSON files with 40,000 customers each, in Go and in Ruby: the time and the memory of the process.
# Needs Go and Linux.
#
#   ruby bench/json/run.rb

$LOAD_PATH.unshift File.expand_path('../../lib', __dir__)

require 'json'
require 'open3'
require 'ract'
require 'tmpdir'

FILES = 8

module Customers
  def self.sum(file) = JSON.parse(File.read("#{file}.json")).sum { |customer| customer['price'] }

  def self.write(file)
    random = Random.new(file)

    list = Array.new(40_000) do |id|
      { id:, name: "Customer #{random.rand(99_999)}", email: "c#{id}@example.com", price: random.rand(9_999) / 100.0,
        active: id.even?, tags: ['vip', 'new'], address: { city: 'Sao Paulo', zip: random.rand(9_999_999).to_s }, }
    end

    File.write("#{file}.json", JSON.generate(list))
  end
end

def channel
  jobs = Ract.make(:chan, FILES)
  sums = Ract.make(:chan, FILES)
  wg   = Ract.make(:wait_group)

  4.times do
    wg.go do
      jobs.each do |file|
        sums << Customers.sum(file)
      end
    end
  end

  FILES.times do |file|
    jobs << file
  end
  jobs.close
  wg.wait
end

ROUNDS = {
  'ruby' => -> { FILES.times { |file| Customers.sum(file) } },
  'threads' => -> { Array.new(FILES) { |file| Thread.new { Customers.sum(file) } }.each(&:value) },
  'ract' => -> { Ract.all(Array.new(FILES) { |file| Ract.go { Customers.sum(file) } }) },
  'channel' => -> { channel },
}.freeze

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)

def measure(mode, rounds)
  times = Array.new(rounds) do
    GC.start
    start = now
    ROUNDS.fetch(mode).call
    now - start
  end

  puts "#{times.sort[rounds / 2]} #{File.read('/proc/self/status')[/VmHWM:\s+(\d+)/, 1]}"
end

# The time is the middle one of 7 rounds, and the memory is the one of a process with a single round.
def row(title, *)
  time, memory = [7, 1].map do |rounds|
    output, status = Open3.capture2(*, rounds.to_s)
    abort "#{title} failed" unless status.success?

    output.split.map(&:to_f)
  end

  puts "| #{title} | #{time.first.round} ms | #{(memory.last / 1024).round} MB |"
end

if ARGV.any?
  measure(ARGV[0], ARGV[1].to_i)
else
  Dir.mktmpdir do |folder|
    system('go', 'build', '-o', "#{folder}/go", "#{__dir__}/main.go", exception: true)
    Dir.chdir(folder)
    FILES.times { |file| Customers.write(file) }

    ruby = [RbConfig.ruby, '--yjit', "#{__dir__}/run.rb"]

    puts '| | Time | Memory |', '|---|---|---|'
    row('Ruby', *ruby, 'ruby')
    row('Ruby, threads', *ruby, 'threads')
    row('Ruby, Ract', *ruby, 'ract')
    row('Go, `map[string]any`', './go', 'map', 'serial')
    row('Go, `map[string]any`, goroutines', './go', 'map', 'parallel')
    row('Go, struct', './go', 'struct', 'serial')
    row('Go, struct, goroutines', './go', 'struct', 'parallel')

    puts '', '| 4 workers and a channel | Time | Memory |', '|---|---|---|'
    row('Ruby, Ract', *ruby, 'channel')
    row('Go, `map[string]any`', './go', 'map', 'channel')
    row('Go, struct', './go', 'struct', 'channel')
  end
end
