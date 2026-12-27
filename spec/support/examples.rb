# frozen_string_literal: true

# Runs a script in a new Ruby, for what needs its own process.
module Script
  LIB = File.expand_path('../../lib', __dir__)

  def self.run(code)
    IO.popen([RbConfig.ruby, '-W1', "-I#{LIB}", '-rract', '-e', code], err: [:child, :out], &:read)
  end
end

class Shop
  include Ract::Async

  attr_reader :sold

  def initialize(tax: 2, sold: [1, 2])
    @tax = tax
    @sold = sold
  end

  def price(value) = go { value * @tax }
  def total(values) = go { values.sum { |value| with_tax(value) } }
  def sell(value) = go { @sold << value }
  def change_tax = go { @tax = 9 }
  def nested = go { [1, 2].map { |value| go { value * @tax } }.map(&:value) }

  private

  def with_tax(value) = value * @tax
end
