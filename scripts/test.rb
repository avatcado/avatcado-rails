# frozen_string_literal: true

if ENV["AVATCADO_TEST_SDK"]
  version = ENV.fetch("RAILS_VERSION")
  gem "json", "~> 2.9" if version.start_with?("8.0.")
  gem "railties", version
  gem "activemodel", version
  gem "avatcado", ENV.fetch("AVATCADO_TEST_SDK")
  gem "avatcado-rails", ENV.fetch("AVATCADO_TEST_INSTALLED") if ENV["AVATCADO_TEST_INSTALLED"]
end

Dir[File.expand_path("../tests/*_test.rb", __dir__)].sort.each { |file| require file }

{ "avatcado" => ENV["AVATCADO_TEST_SDK"], "avatcado-rails" => ENV["AVATCADO_TEST_INSTALLED"] }.each do |name, version|
  next unless version
  source = File.join(ENV.fetch("GEM_HOME"), "gems", "#{name}-#{version}")
  abort "Wrong candidate" unless File.realpath(source) == File.realpath(Gem.loaded_specs.fetch(name).full_gem_path)
end
abort "Wrong Rails version" if ENV["RAILS_VERSION"] && Rails.version != ENV["RAILS_VERSION"]
