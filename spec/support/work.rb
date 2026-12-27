# frozen_string_literal: true

# What a `go` block calls in the specs: an RSpec example cannot be copied, so the block must not use self.
module Work
  def self.nap(time, value = time) = sleep(time) && value

  def self.fail(message, error = RuntimeError) = raise(error, message)
end
