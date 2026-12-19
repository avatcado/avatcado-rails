# frozen_string_literal: true

require "avatcado-rails"
require "action_controller/railtie"

class Checkout
  include ActiveModel::Model
  include Avatcado::Rails::Validations

  attr_accessor :vat_number
  validates :vat_number, avatcado_vat: { remote: true }
end

class CheckoutController < ActionController::API
  # In production, persist each verified event with a unique account-scoped
  # key before acknowledging the request. This demo keeps one account in memory.
  INBOX = {}
  LOCK = Mutex.new

  def create
    checkout = Checkout.new(vat_number: params[:vat_number])
    if checkout.valid?
      render json: { decision: "verified" }
    else
      reason = checkout.errors.details.fetch(:vat_number).first.fetch(:error)
      render json: { decision: reason }, status: reason == :review_required ? 409 : 422
    end
  rescue Avatcado::UnavailableError, Avatcado::TimeoutError, Avatcado::NetworkError,
         Avatcado::RateLimitError, Avatcado::InvalidResponseError
    render json: { decision: "retry_later" }, status: 503
  end

  def receive
    event = Avatcado::Rails.verify_webhook(request)
    LOCK.synchronize { INBOX[event.event_key] ||= event } if event.event_key
    head :no_content
  rescue Avatcado::WebhookError
    head :bad_request
  end
end
