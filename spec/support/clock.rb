# frozen_string_literal: true

module Clock
  def seconds
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield

    Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  end

  def collect(chan) = chan.each.to_a

  def eventually?(tries: 100)
    tries.times do
      return true if yield

      sleep 0.02
    end

    false
  end
end
