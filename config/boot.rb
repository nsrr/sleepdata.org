# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../gems.rb", __dir__)

require "bundler/setup" # Set up gems listed in the gems.rb.

# concurrent-ruby 1.3.5 and newer no longer load `logger`, which Rails 6.1 expects to
# already be loaded (before ActiveSupport::LoggerThreadSafeLevel).
require "logger"
