# frozen_string_literal: true

require_relative "test_helper"

class ReliabilityTest < Minitest::Test
  include Avatcado::Rails::TestHelper

  class Form
    include ActiveModel::Model
    include Avatcado::Rails::Validations

    attr_accessor :vat_number
    validates :vat_number, avatcado_vat: { remote: true }
  end

  def test_invalid_injection_cannot_silently_enable_real_http
    [:client, :transport].each do |setting|
      config = Avatcado::Rails::Configuration.new
      config.enabled = true
      config.api_key = "avat_test_sdk_fixture"
      config.public_send("#{setting}=", false)
      error = assert_raises(Avatcado::Rails::ConfigurationError) { config.finalize! }
      refute_includes error.full_message, "avat_test"
    end
  end

  def test_hyphenated_and_rack_signature_names_are_filtered
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    keys = %w[X-Avatcado-Signature X-Vatly-Signature HTTP_X_AVATCADO_SIGNATURE HTTP_X_VATLY_SIGNATURE
              avatcado_webhook_secret signing_secret requester_vat_number vat_number eori_number]
    visible = filter.filter("headers" => keys.to_h { |name| [name, "private"] }, "order_count" => 3)
    assert_equal 3, visible["order_count"]
    keys.each { |name| assert_equal "[FILTERED]", visible.dig("headers", name), name }
  end

  def test_tenant_resolution_errors_do_not_blame_a_suppliers_number
    error = Avatcado::InvalidRequestError.new(
      problem: Struct.new(:code).new("invalid_vat_format"), status: 422
    )
    model = Class.new do
      include ActiveModel::Model
      include Avatcado::Rails::Validations
      attr_accessor :vat_number
      validates :vat_number, avatcado_vat: { remote: true, client: ->(_) { raise error } }
    end
    form = model.new(vat_number: "DE111111111")
    assert_same error, assert_raises(Avatcado::InvalidRequestError) { form.valid? }
    assert_empty form.errors
  end

  def test_requester_resolution_errors_are_preserved
    error = Avatcado::InvalidRequestError.new(
      problem: Struct.new(:code).new("invalid_vat_format"), status: 422
    )
    model = Class.new do
      include ActiveModel::Model
      include Avatcado::Rails::Validations
      attr_accessor :vat_number
      validates :vat_number, avatcado_vat: { remote: true, requester_vat_number: ->(_) { raise error } }
    end
    with_avatcado do |mock|
      form = model.new(vat_number: "DE111111111")
      assert_same error, assert_raises(Avatcado::InvalidRequestError) { form.valid? }
      assert_empty form.errors
      assert_equal 0, mock.calls
    end
  end

  def test_unknown_results_from_an_injected_client_require_review
    meta = Struct.new(:source, :source_status, :cached?, :stale?)
    data = Struct.new(:valid?)
    result = Struct.new(:meta, :data)
    [[nil, "vies", false, false], [true, "vies", nil, false], [false, "", false, false],
     [true, "vies", false, nil]].each do |valid, registry, cached, stale|
      row = result.new(meta.new(registry, "live", cached, stale), data.new(valid))
      service = Object.new
      service.define_singleton_method(:validate) { |**| row }
      custom = Struct.new(:vat, :eori).new(service, service)
      Avatcado::Rails.with_client(custom) do
        form = Form.new(vat_number: "DE111111111")
        refute form.valid?
        assert form.errors.of_kind?(:vat_number, :review_required)
        refute form.errors.of_kind?(:vat_number, :not_registered)
      end
    end
  end

  def test_pasted_identifier_survives_local_and_remote_validation
    with_avatcado do |mock|
      mock.vat("DE111111111", :valid)
      assert Form.new(vat_number: "DE\u00A0111111111").valid?
    end
  end

  def test_malformed_remote_evidence_stays_unresolved
    with_avatcado do |mock|
      mock.respond(method: "GET", path: "/v1/validate?vat_number=DE111111111",
                   body: { data: { valid: false, vat_number: "DE111111111", country_code: "DE", company: nil,
                                   requested_at: "2026-01-15T12:00:00Z" },
                           meta: { request_id: "offline", source: "", source_status: "live", cached: false, stale: false } })
      form = Form.new(vat_number: "DE111111111")
      assert_raises(Avatcado::InvalidResponseError) { form.valid? }
      assert_empty form.errors
    end
  end
end
