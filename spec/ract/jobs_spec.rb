# frozen_string_literal: true

require 'sidekiq'
require 'active_job'

RSpec.describe 'jobs' do
  it 'uses go in perform, and gives the error to Sidekiq' do
    stub_const('SalesJob', Class.new do
      include Sidekiq::Job
      include Ract::Async

      def perform(rows) = Ract.all(rows.map { |row| go { total(row) } }).sum
      def total(row) = row.split(',').sum { |price| Integer(price) }
    end)

    expect(SalesJob.new.perform(['1,2', '3,4'])).to eq(10)
    expect { SalesJob.new.perform(['1,x']) }.to raise_error(ArgumentError, /invalid value/)
  end

  it 'refuses async def perform in Sidekiq' do
    build = lambda do
      Class.new do
        include Sidekiq::Job
        include Ract::Async

        async def perform = 1
      end
    end

    expect { build.call }.to raise_error(ArgumentError, /async def perform: the job would finish before the work/)
  end

  it 'refuses async def perform in Active Job' do
    build = lambda do
      Class.new(ActiveJob::Base) do
        include Ract::Async

        async def perform = 1
      end
    end

    expect { build.call }.to raise_error(ArgumentError, /async def perform/)
  end

  it 'accepts async def perform outside a job' do
    klass = Class.new do
      include Ract::Async

      async def perform = 1
    end

    expect(klass.new.perform.value).to eq(1)
  end
end
