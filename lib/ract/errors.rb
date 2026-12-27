# frozen_string_literal: true

module Ract
  class Error < StandardError; end

  # Sending on a closed chan, or closing it twice.
  class Closed < Error; end

  # A `go` block, or a message, that cannot be copied.
  class IsolationError < Error; end

  # `value` or `Ract.all` passed its timeout.
  class TimeoutError < Error; end
end
