# frozen_string_literal: true

require_relative "lib/avatcado/rails/version"

Gem::Specification.new do |spec|
  spec.name = "avatcado-rails"
  spec.version = Avatcado::Rails::VERSION
  spec.authors = ["Remco de Jongh"]
  spec.summary = "Avatcado clients, validation and testing helpers for Rails"
  spec.description = "Configure Avatcado in Rails, check VAT, GST and EORI formats locally and opt in to remote verification."
  spec.homepage = "https://github.com/avatcado/avatcado-rails"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"
  spec.files = Dir["lib/**/*.rb", "sig/**/*.rbs"].sort + %w[LICENSE README.md CHANGELOG.md SECURITY.md]
  spec.require_paths = ["lib"]
  spec.add_dependency "avatcado", "~> #{Avatcado::Rails::SDK_VERSION}"
  spec.add_dependency "railties", ">= 8.0", "< 8.2"
  spec.add_dependency "activemodel", ">= 8.0", "< 8.2"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "documentation_uri" => "https://docs.avatcado.com",
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }
end
