# frozen_string_literal: true

require_relative "test_helper"

class ValidationsTest < Minitest::Test
  include Avatcado::Rails::TestHelper

  class Customer
    include ActiveModel::Model
    include Avatcado::Rails::Validations
    attr_accessor :vat_number, :eori_number
    validates :vat_number, avatcado_vat: true
    validates :eori_number, avatcado_eori: true, allow_blank: true
  end

  class VerifiedCustomer
    include ActiveModel::Model
    include Avatcado::Rails::Validations
    attr_accessor :vat_number, :eori_number
    validates :vat_number, avatcado_vat: { remote: true }, allow_nil: true
    validates :eori_number, avatcado_eori: { remote: true }, allow_nil: true
  end

  def test_default_validation_never_calls_the_api
    with_avatcado do |mock|
      assert Customer.new(vat_number: "DE000000000").valid?
      assert Customer.new(vat_number: "ABN 51 824 753 556", eori_number: "GB111111111111").valid?
      malformed = Customer.new(vat_number: "DE123", eori_number: "GB123")
      refute malformed.valid?
      assert malformed.errors.of_kind?(:vat_number, :malformed)
      assert malformed.errors.of_kind?(:eori_number, :malformed)
      unsupported = Customer.new(vat_number: "ZZ111111111")
      refute unsupported.valid?
      assert unsupported.errors.of_kind?(:vat_number, :unsupported)
      assert_equal 0, mock.calls
    end
  end

  def test_explicit_remote_validations
    with_avatcado do |mock|
      mock.vat("DE111111111", :valid).eori("GB111111111111", :invalid)
      customer = VerifiedCustomer.new(vat_number: "DE111111111", eori_number: "GB111111111111")
      refute customer.valid?
      assert customer.errors.of_kind?(:eori_number, :not_registered)
      assert_empty customer.errors[:vat_number]
      refute_includes customer.errors.full_messages.join, "GB111111111111"
    end
  end

  def test_malformed_input_stops_before_remote_lookup
    with_avatcado do |mock|
      customer = VerifiedCustomer.new(vat_number: "DE123")
      refute customer.valid?
      assert customer.errors.of_kind?(:vat_number, :malformed)
      assert_equal 0, mock.calls
    end
  end

  def test_remote_outage_never_creates_a_negative_validation
    with_avatcado do |mock|
      mock.vat("DE999999999", :unavailable)
      customer = VerifiedCustomer.new(vat_number: "DE999999999")
      assert_raises(Avatcado::UnavailableError) { customer.valid? }
      assert_empty customer.errors
    end
  end

  def test_stale_answers_need_review
    with_avatcado do |mock|
      mock.vat("DE555555555", :stale)
      customer = VerifiedCustomer.new(vat_number: "DE555555555")
      refute customer.valid?
      assert customer.errors.of_kind?(:vat_number, :review_required)
      refute customer.errors.of_kind?(:vat_number, :not_registered)
    end
  end

  def test_record_specific_client_and_requester
    model = Class.new do
      include ActiveModel::Model
      include Avatcado::Rails::Validations
      attr_accessor :client, :number, :requester
      validates :number, avatcado_vat: { remote: true, client: ->(record) { record.client },
                                        requester_vat_number: ->(record) { record.requester }, cache: false, fallback: true }
    end
    Avatcado::Testing.mock do |mock|
      mock.respond(method: "GET",
                   path: "/v1/validate?vat_number=DE111111111&requester_vat_number=NL111111111B01&cache=false&fallback=true",
                   body: { data: { valid: true, vat_number: "DE111111111", country_code: "DE", company: nil,
                                   requested_at: "2026-01-15T12:00:00Z" },
                           meta: { request_id: "offline", source: "vies", source_status: "live", cached: false, stale: false } })
      assert model.new(client: mock.client, number: "DE111111111", requester: "NL111111111B01").valid?
    end
  end

  def test_invalid_validator_options_fail_early
    [{ remote: "true" }, { cache: true }, { remote: true, cache: "false" }, { remot: true }].each do |options|
      assert_raises(ArgumentError) do
        Class.new do
          include ActiveModel::Model
          include Avatcado::Rails::Validations
          validates :vat_number, avatcado_vat: options
        end
      end
    end
  end

  def test_standard_active_model_contexts_and_conditions
    model = Class.new do
      include ActiveModel::Model
      include Avatcado::Rails::Validations
      attr_accessor :number, :check
      validates :number, avatcado_vat: { remote: true }, if: :check, on: :checkout
    end
    with_avatcado do |mock|
      mock.vat("DE111111111", :valid)
      record = model.new(number: "DE111111111", check: false)
      assert record.valid?(:checkout)
      record.check = true
      assert record.valid?
      assert_equal 0, mock.calls
      assert record.valid?(:checkout)
    end
  end

  def test_record_specific_client_cannot_silently_fall_back
    model = Class.new do
      include ActiveModel::Model
      include Avatcado::Rails::Validations
      attr_accessor :number
      validates :number, avatcado_vat: { remote: true, client: ->(_) { nil } }
    end
    assert_raises(Avatcado::Rails::ConfigurationError) { model.new(number: "DE111111111").valid? }
  end
end
