# frozen_string_literal: true

require_relative "test_helper"

class ConfigurationTest < Minitest::Test
  include Avatcado::Rails::TestHelper

  def test_railtie_boot_and_overrides
    config = Rails.application.config.avatcado
    assert_instance_of Avatcado::Rails::Configuration, config
    assert_same config.client, Avatcado::Rails.client
    assert config.frozen?
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ vat_number: "[FILTERED]", eori_number: "[FILTERED]" },
                 filter.filter(vat_number: "synthetic", eori_number: "synthetic"))
    refute_includes config.inspect, "synthetic-webhook-key"
    refute_includes config.to_json, "synthetic-webhook-key"
  end

  def test_local_checks_work_while_remote_client_is_disabled
    config = Avatcado::Rails::Configuration.new
    config.finalize!
    refute config.enabled?
    assert_raises(Avatcado::Rails::DisabledError) { config.client }
    assert_equal :recognized, Avatcado::Format.vat("DE000000000")
  end

  def test_invalid_configuration_is_rejected_at_boot
    [{ enabled: true }, { enabled: "yes" }, { enabled: true, client: Object.new },
     { enabled: true, api_key: "synthetic-key", retries: -1 }, { enabled: true, api_key: "synthetic-key", timeout: 0 },
     { enabled: true, api_key: "synthetic-key", total_timeout: -1 }, { webhook_secret: " " },
     { notifications: 1 }].each do |options|
      config = Avatcado::Rails::Configuration.new
      options.each { |key, value| config.public_send("#{key}=", value) }
      error = assert_raises(Avatcado::Rails::ConfigurationError) { config.finalize! }
      refute_includes error.full_message, "synthetic-key"
    end
  end

  def test_default_client_and_instrumentation
    config = Avatcado::Rails::Configuration.new
    config.enabled = true
    config.api_key = "avat_test_sdk_fixture"
    config.timeout = 1.5
    config.total_timeout = 4
    config.retries = 1
    config.max_retry_delay = 0.1
    mock = Avatcado::Testing::Mock.new.vat("DE111111111", :valid)
    config.transport = mock
    config.finalize!
    events = []
    listener = ->(*args) { events << args.last }
    ActiveSupport::Notifications.subscribed(listener, "request.avatcado") do
      answer = config.client.vat.validate(vat_number: "DE111111111", request_id: "opaque-private-id")
      assert answer.data.valid?
    end
    assert mock.verify!
    assert_equal 1, events.size
    event = events.first
    assert_equal "/v1/validate", event.fetch(:path)
    assert_equal 200, event.fetch(:status)
    assert_equal false, event.fetch(:will_retry)
    refute_match(/DE111111111|opaque-private-id|avat_test/, events.inspect)
  end

  def test_block_is_nested_and_restored_after_exceptions
    original = Avatcado::Rails.client
    with_avatcado do |outer|
      assert_same outer.client, Avatcado::Rails.client
      assert_raises(RuntimeError) do
        with_avatcado do |inner|
          assert_same inner.client, Avatcado::Rails.client
          raise "simulated"
        end
      end
      assert_same outer.client, Avatcado::Rails.client
      assert_same original, Thread.new { Avatcado::Rails.client }.value
    end
    assert_same original, Avatcado::Rails.client
  end

  def test_unused_stubs_fail
    assert_raises(Avatcado::Testing::ExpectationError) do
      with_avatcado { |mock| mock.vat("DE111111111", :valid) }
    end
  end

  def test_instrumentation_can_be_disabled
    config = Avatcado::Rails::Configuration.new
    config.enabled = true
    config.notifications = false
    config.api_key = "avat_test_sdk_fixture"
    config.transport = Avatcado::Testing::Mock.new.vat("DE111111111", :valid)
    config.finalize!
    ActiveSupport::Notifications.subscribed(->(*) { flunk }, "request.avatcado") do
      assert config.client.vat.validate(vat_number: "DE111111111").data.valid?
    end
  end
end
