# frozen_string_literal: true

# Gives `go`, `ract`, `defer` and `async def` to every class, without `include Ract`.
#
#   gem 'ract', require: 'ract/global'
require 'ract'

Object.include(Ract)
