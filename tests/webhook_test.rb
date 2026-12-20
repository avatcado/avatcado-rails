# frozen_string_literal: true

require_relative "test_helper"

class WebhookTest < Minitest::Test
  SECRET = "synthetic-webhook-key"
  RAW = JSON.generate(event: "test", data: { message: "Ready" }, created_at: "2026-01-15T12:00:00Z")

  def request(raw: RAW, stamp: Time.now, conflict: false)
    env = Rack::MockRequest.env_for("/receive", method: "POST", input: raw)
    Avatcado::Testing.sign_webhook(body: RAW, secret: SECRET, now: stamp).each do |name, value|
      env["HTTP_#{name.tr("-", "_").upcase}"] = value
    end
    env["HTTP_X_AVATCADO_SIGNATURE"] += ",duplicate" if conflict
    ActionDispatch::Request.new(env)
  end

  def test_verifies_original_body_after_rails_has_read_it
    action = request
    assert_equal RAW, action.raw_post
    event = Avatcado::Rails.verify_webhook(action)
    assert_instance_of Avatcado::TestEvent, event
    assert_equal "Ready", event.data.message
  end

  def test_tampering_expiry_and_duplicate_signatures
    assert_raises(Avatcado::WebhookError) { Avatcado::Rails.verify_webhook(request(raw: RAW + " ")) }
    assert_raises(Avatcado::WebhookError) { Avatcado::Rails.verify_webhook(request(stamp: Time.now - 301)) }
    assert_raises(Avatcado::WebhookError) { Avatcado::Rails.verify_webhook(request(conflict: true)) }
    assert_raises(Avatcado::WebhookError) { Avatcado::Rails.verify_webhook(request, secret: "wrong") }
  end

  def test_missing_secret_has_no_fallback
    config = Avatcado::Rails::Configuration.new.finalize!
    assert_raises(Avatcado::Rails::ConfigurationError) { config.webhook_secret }
  end
end
