# frozen_string_literal: true

require "minitest/autorun"
require "stringio"

if ENV["RAILS_VERSION"]
  gem "json", "~> 2.9" if ENV.fetch("RAILS_VERSION").start_with?("8.0.")
  gem "railties", ENV.fetch("RAILS_VERSION")
  gem "activemodel", ENV.fetch("RAILS_VERSION")
end

require "avatcado-rails"
require "avatcado/rails/testing"
require "action_controller/railtie"

class TestApplication < Rails::Application
  config.load_defaults 8.0
  config.eager_load = false
  config.action_dispatch.show_exceptions = :none
  config.logger = ActiveSupport::Logger.new(IO::NULL)
  config.hosts.clear
  config.secret_key_base = "synthetic" * 16
  config.avatcado.enabled = true
  config.avatcado.client = Avatcado::Testing::Mock.new.client
  config.avatcado.webhook_secret = "synthetic-webhook-key"
end

TestApplication.initialize!
