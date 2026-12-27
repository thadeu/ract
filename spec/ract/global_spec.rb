# frozen_string_literal: true

RSpec.describe 'ract/global' do
  def global(code) = Script.run("require 'ract/global'\n#{code}")

  it 'gives every word to a class without include' do
    output = global(<<~RUBY)
      class Report
        def initialize = @tax = 2
        def total = [go { 5 * @tax }, ract { 6 * @tax }].map(&:value)
        async def rates = defer { puts 'end' } || :rates
        async def self.all = :all
      end

      p Report.new.total, Report.new.rates.value, Report.all.value
    RUBY

    expect(output).to eq("end\n[10, 12]\n:rates\n:all\n")
  end

  it 'reaches classes and objects made before it' do
    output = Script.run(<<~RUBY)
      class Old; def run = go { 7 }.value; end
      old = Old.new
      require 'ract/global'
      p old.run
    RUBY

    expect(output).to eq("7\n")
  end

  it 'works in a module, for its own methods and for who includes it' do
    output = global(<<~RUBY)
      module Rates
        async def self.load = :load
        async def rate = :rate
      end

      class Quote; include Rates; end
      p Rates.load.value, Quote.new.rate.value
    RUBY

    expect(output).to eq(":load\n:rate\n")
  end

  it 'works at the top level' do
    expect(global("async def one = 1\np one.value, go { 2 }.value")).to eq("1\n2\n")
  end

  it 'does not take the names of the constants of the app' do
    output = global(<<~RUBY)
      p [:Task, :Chan, :Select, :Scope, :Error, :Closed, :TimeoutError].select { Object.const_defined?(it) }
      class Task < Struct.new(:title); end
      class Board; def task = Task.new('buy').title; end
      p Board.new.task
    RUBY

    expect(output).to eq("[]\n\"buy\"\n")
  end

  it 'keeps the words private, so a proxy still gets the calls' do
    output = global(<<~RUBY)
      class Proxy; def method_missing(name, *) = [:proxy, name]; def respond_to_missing?(*) = false; end
      p Proxy.new.go, Proxy.new.defer, 'text'.respond_to?(:go), String.respond_to?(:async)
    RUBY

    expect(output).to eq("[:proxy, :go]\n[:proxy, :defer]\nfalse\nfalse\n")
  end

  it 'gives way to the methods of a class with the same names' do
    output = global(<<~RUBY)
      class Game; def go = :mine; def play = go; end
      Script = Struct.new(:defer, :async)
      p Game.new.play, Script.new(1, 2).to_a, Script.new(1, 2).defer
    RUBY

    expect(output).to eq(":mine\n[1, 2]\n1\n")
  end

  it 'gives way to the columns of a model' do
    output = global(<<~RUBY)
      require 'active_record'
      ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: ':memory:')
      ActiveRecord::Schema.verbose = false
      ActiveRecord::Schema.define { create_table(:tasks) { |t| t.string :go; t.string :defer; t.string :async } }

      class Task < ActiveRecord::Base
        async def later = title
        def title = go.upcase
      end

      task = Task.create!(go: 'a', defer: 'b', async: 'c')
      p task.reload.attributes.values.drop(1), task.go, task.defer, task.later.value
    RUBY

    expect(output).to eq("[\"a\", \"b\", \"c\"]\n\"a\"\n\"b\"\n\"A\"\n")
  end

  it 'is not there with a plain require' do
    expect(Script.run('class A; def run = go { 1 }; end; A.new.run')).to match(/undefined method 'go'/)
  end
end

RSpec.describe 'include Ract::Async' do
  it 'does not hide the constants of the app' do
    output = Script.run(<<~RUBY)
      class Task; end
      class Report; include Ract::Async; def names = [Task, defined?(Chan), defined?(NAME)]; end
      p Report.new.names
    RUBY

    expect(output).to eq("[Task, nil, nil]\n")
  end

  it 'is the only way: include Ract tells what to use' do
    expect { Class.new { include Ract } }.to raise_error(Ract::Error, /use include Ract::Async/)
  end

  it 'works in a module that a class includes' do
    rates = Module.new do
      include Ract::Async

      def double = go { 2 * 2 }
      async def rate = :rate
    end

    quote = Class.new { include rates }.new

    expect([quote.double.value, quote.rate.value]).to eq([4, :rate])
  end
end
