# frozen_string_literal: true

require "minitest/autorun"
require_relative "verify_package"

class GateTest < Minitest::Test
  def test_incomplete_or_skipped_suite
    complete = PackageCheck.required_tests.map { |name| "#{name} = 0.01 s = ." }.join("\n")
    report = complete + "\n#{PackageCheck.required_tests.size} runs, 563 assertions, 0 failures, 0 errors, 0 skips\n"
    assert PackageCheck.check_tests(report)
    assert_raises(RuntimeError) { PackageCheck.check_tests(report.sub("ReliabilityTest#", "MissingTest#")) }
    assert_raises(RuntimeError) { PackageCheck.check_tests(report.sub("0 skips", "1 skips")) }
    assert_raises(RuntimeError) { PackageCheck.check_tests(report.sub("test_contract_invalid", "test_missing")) }
    assert_raises(RuntimeError) { PackageCheck.check_tests(report.sub("0 errors", "1 errors")) }
  end

  def test_damaged_or_missing_gem
    Dir.mktmpdir do |dir|
      file = File.join(dir, "avatcado-rails-0.1.0.gem")
      assert_raises(RuntimeError) { PackageCheck.check_archive(file) }
      File.binwrite(file, "damaged")
      assert_raises(RuntimeError) { PackageCheck.check_archive(file) }
    end
  end

  def test_prerelease_is_rejected
    assert PackageCheck.release_version?("0.1.0")
    refute PackageCheck.release_version?("0.1.0.pre")
    refute PackageCheck.release_version?("1.0")
    refute PackageCheck.release_version?("")
    refute PackageCheck.release_version?(nil)
  end

  def test_sdk_requirement_is_literal_and_matches_the_supported_version
    # Dependabot replaces interpolated requirements when it sanitizes the gemspec.
    path = File.join(PackageCheck::ROOT, "avatcado-rails.gemspec")
    declarations = File.readlines(path).map(&:strip).grep(/\Aspec\.add_dependency "avatcado",/)
    assert_equal [%Q(spec.add_dependency "avatcado", "~> #{PackageCheck::SDK_VERSION}")], declarations
  end

  def test_missing_or_incompatible_sdk
    assert_raises(RuntimeError) { PackageCheck.check_sdk(nil) }
    assert_raises(RuntimeError) { PackageCheck.check_sdk("missing.gem") }
    %w[0.1.0.pre 0.1.1 0.2.0 0.0.1].each do |version|
      refute PackageCheck.sdk_version?(version)
    end
    assert PackageCheck.sdk_version?("0.1.0")
  end

  def test_readme_matches_runnable_example
    example = File.read(File.join(PackageCheck::ROOT, "examples/checkout/checkout.rb"))
    readme = File.read(File.join(PackageCheck::ROOT, "README.md"))
    assert_includes readme, "```ruby\n#{example}```"
  end

  def test_invalid_source_selection_stops_before_archiving
    ["not-a-pin", "0" * 40, ""].each do |revision|
      Dir.mktmpdir do |dir|
        output = File.join(dir, "candidate")
        _, _, status = Open3.capture3({ "AVATCADO_RUBY_REVISION" => revision },
                                      "bash", "scripts/prepare_sdk", output, ".", chdir: PackageCheck::ROOT)
        assert_equal 64, status.exitstatus
        refute File.exist?(File.join(output, "source"))
      end
    end
  end

  def test_registry_selection_requires_an_independent_digest
    Dir.mktmpdir do |dir|
      command = File.join(dir, "gem")
      File.write(command, <<~'SH')
        #!/bin/sh
        printf 'synthetic package' > avatcado-0.1.0.gem
      SH
      File.chmod(0o700, command)
      [["", ""], ["", "not-a-digest"], ["a" * 40, "b" * 64], ["", "0" * 64]].each_with_index do |(revision, digest), index|
        out = File.join(dir, "attempt-#{index}")
        env = { "AVATCADO_RUBY_REVISION" => revision, "AVATCADO_RUBY_REGISTRY_SHA256" => digest,
                "PATH" => dir + File::PATH_SEPARATOR + ENV.fetch("PATH") }
        _, _, status = Open3.capture3(env, "bash", "scripts/prepare_sdk", out, chdir: PackageCheck::ROOT)
        assert_equal 64, status.exitstatus
        refute File.exist?(File.join(out, "source"))
        refute File.exist?(File.join(out, "avatcado-0.1.0.gem"))
      end
    end
  end
end
