# frozen_string_literal: true

require_relative 'lib/ract/version'

Gem::Specification.new do |spec|
  spec.name = 'ract'
  spec.version = Ract::VERSION

  spec.authors = ['Thadeu Esteves Jr']
  spec.email = ['tadeuu@gmail.com']
  spec.summary = 'Go in Ruby: parallel blocks, background methods, chans, wait groups and select'
  spec.description = 'Write concurrent and parallel Ruby as simply as Go: go { }, async def, Ract.all, chans, ' \
                     'wait groups, select and defer. No dependencies.'
  spec.homepage = 'https://github.com/thadeu/ract'
  spec.license = 'MIT'

  # The release candidates of 4.1 sort before 4.1, and they work.
  spec.required_ruby_version = '>= 4.1.0.rc1'

  spec.metadata['source_code_uri'] = spec.homepage
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = Dir['lib/**/*.rb', 'CHANGELOG.md', 'LICENSE', 'README.md', base: __dir__]
  spec.require_paths = ['lib']
end
