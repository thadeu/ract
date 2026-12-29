# frozen_string_literal: true

require 'etc'
require 'open3'
require 'prism'
require 'tmpdir'

# Every Ruby example of docs/ has to be valid. One followed by a `text` block also runs, and has to print that text.
module Docs
  FOLDER = File.expand_path('../../docs', __dir__)
  LIB = File.expand_path('../../lib', __dir__)
  EXAMPLE = /^```ruby\n(?<code>.*?)^```\n(?:\n```text\n(?<output>.*?)^```\n)?/m

  Example = Struct.new(:place, :code, :output, :printed, :errors)

  def self.pages = Dir["#{FOLDER}/*.md"]

  def self.examples = @examples ||= pages.flat_map { |page| read(page) }

  def self.read(page)
    text = File.read(page)

    text.to_enum(:scan, EXAMPLE).map do
      found = Regexp.last_match
      line = found.pre_match.count("\n") + 2

      Example.new("#{File.basename(page)}:#{line}", found[:code], found[:output])
    end
  end

  # Each one starts a Ruby, so a few run at the same time.
  def self.run_all
    jobs = Queue.new(examples.select(&:output)).close

    Array.new(Etc.nprocessors.clamp(1, 4)) { Thread.new { run(jobs.pop) until jobs.empty? } }.each(&:join)
  end

  def self.run(example)
    return unless example

    Dir.mktmpdir do |folder|
      command = [RbConfig.ruby, "-I#{LIB}", '-rract', '-rtimeout', '-e', "Timeout.timeout(15) do\n#{example.code}\nend"]

      example.printed, example.errors, = Open3.capture3(*command, chdir: folder)
    end
  end

  # The names of the headings of a page, as GitHub writes them in a link.
  def self.anchors(page)
    text = File.read(page).gsub(/^```.*?^```$/m, '')

    text.scan(/^#+ (.+)$/).flatten.map { |title| title.downcase.gsub(/[^\w\- ]/, '').tr(' ', '-') }
  end
end

RSpec.describe 'docs' do
  before(:context) { Docs.run_all }

  Docs.examples.each do |example|
    if example.output
      it "prints what the page says, in #{example.place}" do
        expect(example.printed).to eq(example.output), <<~TEXT
          expected:
          #{example.output}
          got:
          #{example.printed}
          #{example.errors}
        TEXT
      end
    else
      it "is valid Ruby, in #{example.place}" do
        expect(Prism.parse(example.code).errors.map(&:message)).to eq([])
      end
    end
  end

  Docs.pages.each do |page|
    it "has no broken link, in #{File.basename(page)}" do
      links = File.read(page).scan(/\]\((?!http)([^)#]*)(?:#([^)]+))?\)/)

      broken = links.reject do |file, anchor|
        target = file.empty? ? page : File.join(Docs::FOLDER, file)

        File.exist?(target) && (anchor.nil? || Docs.anchors(target).include?(anchor))
      end

      expect(broken).to eq([])
    end
  end
end
