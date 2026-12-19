# frozen_string_literal: true

# Run a real Rails application in process, with isolated synthetic requests.
ENV["RAILS_ENV"] = "test"
if ENV["RAILS_VERSION"]
  gem "json", "~> 2.9" if ENV.fetch("RAILS_VERSION").start_with?("8.0.")
  gem "railties", ENV.fetch("RAILS_VERSION")
  gem "activemodel", ENV.fetch("RAILS_VERSION")
end
require_relative "checkout"
require "avatcado/rails/testing"

class CheckoutApplication < Rails::Application
  config.load_defaults 8.0
  config.eager_load = false
  config.action_dispatch.show_exceptions = :none
  config.logger = ActiveSupport::Logger.new(IO::NULL)
  config.hosts << "example.org"
  config.secret_key_base = "synthetic" * 16
  config.avatcado.enabled = true
  config.avatcado.client = Avatcado::Testing::Mock.new.client
  config.avatcado.webhook_secret = "synthetic"
end

CheckoutApplication.initialize!
CheckoutApplication.routes.draw do
  post "/checkout", to: "checkout#create"
  post "/receive", to: "checkout#receive"
end

class Demo
  include Avatcado::Rails::TestHelper

  def run
    request = Rack::MockRequest.new(CheckoutApplication)
    [["DE111111111", :valid], ["DE000000000", :invalid], ["DE123", nil],
     ["DE555555555", :stale], ["DE999999999", :unavailable]].each do |number, outcome|
      with_avatcado do |mock|
        mock.vat(number, outcome) if outcome
        result = request.post("/checkout", "HTTP_HOST" => "example.org", params: { vat_number: number })
        puts "#{result.status} #{JSON.parse(result.body).fetch("decision")}"
      end
    end
    raw = JSON.generate(event: "test", data: { message: "Ready" }, created_at: "2026-01-15T12:00:00Z")
    headers = Avatcado::Testing.sign_webhook(body: raw, secret: "synthetic")
    env = headers.transform_keys { |k| "HTTP_#{k.upcase.tr("-", "_")}" }
    puts "#{request.post("/receive", env.merge("HTTP_HOST" => "example.org", input: raw)).status} webhook"
  end
end

Demo.new.run if $PROGRAM_NAME == __FILE__
