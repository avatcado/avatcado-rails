# frozen_string_literal: true

source "https://rubygems.org"
gemspec

gem "minitest", "~> 5.27"
gem "rbs", "~> 4.3"
if ENV["RAILS_VERSION"]
  gem "activemodel", ENV.fetch("RAILS_VERSION")
  gem "railties", ENV.fetch("RAILS_VERSION")
  gem "json", "~> 2.9" if ENV.fetch("RAILS_VERSION").start_with?("8.0.")
end
