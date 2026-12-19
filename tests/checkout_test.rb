# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/checkout/checkout"

Rails.application.routes.draw do
  post "/checkout", to: "checkout#create"
  post "/receive", to: "checkout#receive"
end

class CheckoutTest < Minitest::Test
  include Avatcado::Rails::TestHelper

  def test_posted_checkouts
    [["DE111111111", :valid, 200, "verified"], ["DE000000000", :invalid, 422, "not_registered"],
     ["DE123", nil, 422, "malformed"], ["DE555555555", :stale, 409, "review_required"],
     ["DE999999999", :unavailable, 503, "retry_later"]].each do |number, outcome, status, expected|
      with_avatcado do |mock|
        mock.vat(number, outcome) if outcome
        result = Rack::MockRequest.new(Rails.application).post("/checkout", params: { vat_number: number })
        assert_equal status, result.status
        assert_equal({ "decision" => expected }, JSON.parse(result.body))
        refute_includes result.body, number
      end
    end
  end

  def test_checkout_handles_incomplete_remote_answers
    with_avatcado do |mock|
      mock.respond(method: "GET", path: "/v1/validate?vat_number=DE111111111",
                   body: { data: { valid: false }, meta: { cached: false } })
      result = Rack::MockRequest.new(Rails.application).post("/checkout", params: { vat_number: "DE111111111" })
      assert_equal 503, result.status
      assert_equal({ "decision" => "retry_later" }, JSON.parse(result.body))
      refute_includes result.body, "DE111111111"
    end
  end

  def test_signed_webhook_endpoint
    request = Rack::MockRequest.new(Rails.application)
    raw = JSON.generate(event: "test", data: { message: "Ready" }, created_at: "2026-01-15T12:00:00Z")
    headers = Avatcado::Testing.sign_webhook(body: raw, secret: "synthetic-webhook-key")
    env = headers.transform_keys { |k| "HTTP_#{k.upcase.tr("-", "_")}" }
    assert_equal 204, request.post("/receive", env.merge(input: raw)).status
    assert_equal 400, request.post("/receive", env.merge(input: raw + " ")).status
  end
end
