# frozen_string_literal: true

# Gives `go`, `ract`, `defer` and `async def` to every class, without `include Ract::Async`.
#
#   gem 'ract', require: 'ract/global'
require 'ract'

Object.include(Ract::Async)
