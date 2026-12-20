# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "optparse"
require "rbconfig"
require "rubygems/package"
require "tmpdir"
require "zlib"
require_relative "../lib/avatcado/rails/version"

module PackageCheck
  extend self
  ROOT = File.expand_path("..", __dir__)
  NAME = "avatcado-rails"
  VERSION = Avatcado::Rails::VERSION
  SDK_VERSION = Avatcado::Rails::SDK_VERSION
  FILENAME = "#{NAME}-#{VERSION}.gem"
  RUBY = RbConfig.ruby
  CORE_TESTS = %w[
    CheckoutTest#test_checkout_handles_incomplete_remote_answers
    CheckoutTest#test_posted_checkouts
    CheckoutTest#test_signed_webhook_endpoint
    ConfigurationTest#test_block_is_nested_and_restored_after_exceptions
    ConfigurationTest#test_default_client_and_instrumentation
    ConfigurationTest#test_instrumentation_can_be_disabled
    ConfigurationTest#test_invalid_configuration_is_rejected_at_boot
    ConfigurationTest#test_local_checks_work_while_remote_client_is_disabled
    ConfigurationTest#test_railtie_boot_and_overrides
    ConfigurationTest#test_unused_stubs_fail
    ContractTest#test_gateway_rejects_missing_or_unsuitable_targets
    ReliabilityTest#test_invalid_injection_cannot_silently_enable_real_http
    ReliabilityTest#test_hyphenated_and_rack_signature_names_are_filtered
    ReliabilityTest#test_tenant_resolution_errors_do_not_blame_a_suppliers_number
    ReliabilityTest#test_requester_resolution_errors_are_preserved
    ReliabilityTest#test_unknown_results_from_an_injected_client_require_review
    ReliabilityTest#test_pasted_identifier_survives_local_and_remote_validation
    ReliabilityTest#test_malformed_remote_evidence_stays_unresolved
    ValidationsTest#test_default_validation_never_calls_the_api
    ValidationsTest#test_explicit_remote_validations
    ValidationsTest#test_invalid_validator_options_fail_early
    ValidationsTest#test_malformed_input_stops_before_remote_lookup
    ValidationsTest#test_record_specific_client_and_requester
    ValidationsTest#test_record_specific_client_cannot_silently_fall_back
    ValidationsTest#test_remote_outage_never_creates_a_negative_validation
    ValidationsTest#test_stale_answers_need_review
    ValidationsTest#test_standard_active_model_contexts_and_conditions
    WebhookTest#test_missing_secret_has_no_fallback
    WebhookTest#test_tampering_expiry_and_duplicate_signatures
    WebhookTest#test_verifies_original_body_after_rails_has_read_it
  ].freeze

  def release_version?(version)
    version.is_a?(String) && version.match?(/\A(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\z/)
  end

  def required_tests
    root = JSON.parse(File.read(File.join(ROOT, "tests/fixtures/contract-v1.json")))
    cases = root.fetch("cases")
    unless root["version"] == 1 && cases.size == 53 && cases.map { |c| c.fetch("id") }.uniq.size == 53 &&
           cases.map { |c| c.fetch("operation") }.uniq.size == 14 && cases.sum { |c| c.fetch("callbacks", []).size } == 5
      raise "Incomplete contract"
    end
    CORE_TESTS + cases.map { |c| "ContractTest#test_contract_#{c.fetch("id").tr("-", "_")}" }
  end

  def check_tests(report)
    passed = report.scan(/^(\w+#test_\w+) = [\d.]+ s = \.$/).flatten
    summary = report.match(/^(\d+) runs, (\d+) assertions, 0 failures, 0 errors, 0 skips$/)
    unless summary && summary[1].to_i == passed.size && (required_tests - passed).empty? && summary[2].to_i >= 500
      raise "Missing, failed or skipped Ruby tests"
    end
    summary[0]
  end

  def check_archive(file)
    raise "Missing gem" unless File.file?(file) && !File.symlink?(file)
    package = Gem::Package.new(file)
    package.verify
    spec = package.spec
    unless spec.name == NAME && spec.version.to_s == VERSION && release_version?(VERSION) &&
           dependencies(spec) == expected_dependencies && spec.authors == ["Remco de Jongh"] && spec.license == "MIT"
      raise "Unexpected gem metadata"
    end
    expected = Dir.chdir(ROOT) do
      Dir["lib/**/*.rb", "sig/**/*.rbs"] + %w[LICENSE README.md SECURITY.md CHANGELOG.md]
    end
    unless expected.sort == package.contents.sort &&
           %w[lib/avatcado-rails.rb lib/avatcado/rails.rb lib/avatcado/rails/validations.rb sig/avatcado-rails.rbs].all? { |s| expected.include?(s) }
      raise "Incorrect gem contents"
    end
    Dir.mktmpdir("avatcado-content-") do |dir|
      package.extract_files(dir)
      expected.each do |path|
        source = File.join(ROOT, path)
        installed = File.join(dir, path)
        unless !File.symlink?(source) && !File.symlink?(installed) && File.binread(source) == File.binread(installed)
          raise "Gem content differs from checked source"
        end
      end
    end
    true
  rescue Gem::Package::Error, EOFError, Zlib::Error
    raise "Unreadable gem"
  end

  def run(env, directory, *arguments)
    output, errors, status = Open3.capture3(env, *arguments, chdir: directory, unsetenv_others: true)
    raise "Command failed\n#{errors}\n#{output}" unless status.success?
    output
  end

  def dependencies(spec)
    spec.runtime_dependencies.to_h { |d| [d.name, d.requirement] }
  end

  def expected_dependencies
    rails = Gem::Requirement.new(">= 8.0", "< 8.2")
    { "avatcado" => Gem::Requirement.new("~> #{SDK_VERSION}"), "activemodel" => rails, "railties" => rails }
  end

  def sdk_version?(version)
    release_version?(version) && version == SDK_VERSION
  end

  def check_sdk(file)
    raise "Missing SDK candidate" unless file && File.file?(file) && !File.symlink?(file)
    package = Gem::Package.new(file)
    package.verify
    spec = package.spec
    unless spec.name == "avatcado" && sdk_version?(spec.version.to_s) && spec.authors == ["Remco de Jongh"] &&
           spec.license == "MIT" && spec.runtime_dependencies.empty? && package.contents.include?("sig/avatcado.rbs")
      raise "Incompatible Avatcado SDK"
    end
    true
  rescue Gem::Package::Error, EOFError, Zlib::Error
    raise "Unreadable SDK"
  end

  def verify_install(artifact, dir, env)
    run(env, dir, RUBY, "-S", "gem", "install", "--norc", "--local", "--no-document", artifact)
    %w[tests scripts examples].each { |name| FileUtils.cp_r(File.join(ROOT, name), dir) }
    installed = env.merge("AVATCADO_TEST_INSTALLED" => VERSION)
    puts "Installed Rails integration", check_tests(run(installed, dir, RUBY, "scripts/test.rb", "--verbose"))
    # Reproduce a plain require when multiple Rails and JSON versions coexist.
    run(installed.except("RAILS_VERSION"), dir, RUBY, "-ravatcado-rails", "-e", "abort unless defined?(Avatcado::Rails::Railtie)")
    output = run(installed, dir, RUBY, "examples/checkout/app.rb")
    expected = ["200 verified", "422 not_registered", "422 malformed", "409 review_required",
                "503 retry_later", "204 webhook"]
    raise "Unexpected checkout responses" unless output.lines.map(&:chomp) == expected
    _, error, status = Open3.capture3(installed, RUBY, "scripts/gateway.rb", "tests/fixtures/contract-v1.json",
                                     chdir: dir, unsetenv_others: true)
    raise "Gateway did not reject a missing target cleanly" unless status.exitstatus == 1 && error.strip == "Rails gateway checks failed"
  end

  def verify(sdk, output)
    raise "Expected stable version" unless release_version?(VERSION)
    check_sdk(sdk)
    version = ENV.fetch("RAILS_VERSION")
    raise "Choose an exact supported Rails version" unless version.match?(/\A8\.[01]\.\d+(?:\.\d+)?\z/)
    Dir.mktmpdir("avatcado-rails-") do |dir|
      home = File.join(dir, "gems")
      env = ENV.to_h.slice("PATH", "TMPDIR", "LANG")
      env.merge!("HOME" => dir, "GEM_HOME" => home, "GEM_PATH" => ([home] + Gem.path).join(File::PATH_SEPARATOR),
                 "SOURCE_DATE_EPOCH" => "1768478400", "MT_NO_PLUGINS" => "1", "RAILS_ENV" => "test",
                 "RAILS_VERSION" => version, "AVATCADO_TEST_SDK" => SDK_VERSION)
      run(env, dir, RUBY, "-S", "gem", "install", "--norc", "--local", "--no-document", File.expand_path(sdk))
      sdk_signatures = File.join(home, "gems", "avatcado-#{SDK_VERSION}", "sig")
      puts "Rails #{version} source", check_tests(run(env, ROOT, RUBY, "-Ilib", "scripts/test.rb", "--verbose"))
      run(env, ROOT, "rbs", "-I", sdk_signatures, "-I", "sig", "validate")
      artifact = File.join(dir, FILENAME)
      run(env, ROOT, RUBY, "-S", "gem", "build", "--norc", "--strict", "avatcado-rails.gemspec", "--output", artifact)
      check_archive(artifact)
      verify_install(artifact, dir, env)
      check_archive(artifact)
      if output
        raise "Choose a new output directory" if File.exist?(output) || File.symlink?(output)
        FileUtils.mkdir_p(output)
        FileUtils.cp(artifact, File.join(output, FILENAME))
      end
      puts "#{FILENAME} #{Digest::SHA256.file(artifact).hexdigest}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  sdk = output = nil
  OptionParser.new do |opts|
    opts.on("--sdk FILE") { |value| sdk = value }
    opts.on("--out DIRECTORY") { |value| output = value }
  end.parse!
  raise ArgumentError unless ARGV.empty?
  PackageCheck.verify(sdk, output)
end
