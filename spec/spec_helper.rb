# frozen_string_literal: true

if ENV['COV']
  require 'simplecov'

  SimpleCov.start do
    enable_coverage :branch
    add_filter '/spec/'
  end
end

require 'ract'
require 'timeout'

Dir[File.join(__dir__, 'support/**/*.rb')].each { |file| require file }

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.include Clock

  config.around { |example| Timeout.timeout(20) { example.run } }
end
