# frozen_string_literal: true

require 'rails'
require 'active_record'
require 'active_support/current_attributes'
require 'ract/railtie'

RSpec.describe 'Rails' do
  before(:all) do
    @folder = Dir.mktmpdir
    ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: "#{@folder}/test.sqlite3", pool: 2,
                                            checkout_timeout: 1)
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define { create_table(:orders) { |t| t.integer :total } }
    Ract::Railtie.initializers.each { |initializer| initializer.bind(Ract::Railtie.instance).run }
  end

  after(:all) do
    Ract.context = nil
    ActiveRecord::Base.remove_connection
    FileUtils.remove_entry(@folder)
  end

  before do
    stub_const('Order', Class.new(ActiveRecord::Base) { self.table_name = 'orders' })
    stub_const('Current', Class.new(ActiveSupport::CurrentAttributes) { def self.name = 'Current' })
    stub_const('Page', page)
    Current.attribute :user

    Order.delete_all
    Order.create!(total: 10)
  end

  let(:page) do
    Class.new do
      include Ract::Async

      async def total = Order.sum(:total)
      async def user = Current.user
      async def leave = Current.user = 'other'
      async def settings = [Time.zone.name, I18n.locale]
      async def broken = Order.find(0)
      async def lease = ActiveRecord::Base.lease_connection.select_value('select 1')
      def count = go { Order.count }
    end
  end

  it 'reads the database in an async def' do
    expect(Page.new.total.value).to eq(10)
  end

  it 'gives the connection back, even after an error' do
    5.times { expect { Page.new.broken.value }.to raise_error(ActiveRecord::RecordNotFound) }
    20.times { Page.new.lease.value }

    expect(ActiveRecord::Base.connection_pool.stat).to include(dead: 0)
  end

  it 'carries the Current attributes' do
    Current.user = 'ana'

    expect(Page.new.user.value).to eq('ana')
  end

  it 'does not change the Current of the caller' do
    Current.user = 'ana'
    Page.new.leave.value

    expect(Current.user).to eq('ana')
  end

  it 'does not leak the Current to the next task' do
    Current.user = 'ana'
    Page.new.user.value
    Current.user = nil

    expect(Page.new.user.value).to be_nil
  end

  it 'carries the time zone and the locale' do
    I18n.available_locales = [:en, :'pt-BR']

    settings = Time.use_zone('Brasilia') { I18n.with_locale(:'pt-BR') { Page.new.settings.value } }

    expect(settings).to eq(['Brasilia', :'pt-BR'])
  end

  it 'refuses the database inside go' do
    expect { Page.new.count.value }.to raise_error(Ractor::IsolationError)
  end

  it 'uses the database next to go' do
    square = Ract.go { 4 * 4 }

    expect(Ract.all(Page.new.total, square)).to eq([10, 16])
  end
end
