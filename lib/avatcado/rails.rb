# frozen_string_literal: true

# Resolve Active Model before Rails loads its JSON adapter. This keeps
# RubyGems on one dependency set when both supported lines are installed.
require "active_model"
require "rails"
require "active_support/isolated_execution_state"
require "active_support/notifications"
require "avatcado"
require_relative "rails/version"
require_relative "rails/configuration"
require_relative "rails/validations"
require_relative "rails/railtie"

module Avatcado
  module Rails
    CLIENT_KEY = :avatcado_rails_client
    private_constant :CLIENT_KEY

    def self.configuration
      ::Rails.application.config.avatcado
    end

    # Resolve the current override before the application-wide client.
    def self.client
      ActiveSupport::IsolatedExecutionState[CLIENT_KEY] || configuration.client
    end

    # Authenticate the original Action Dispatch entity. Never reconstruct
    # signed bytes from Rails parameters or application JSON serializers.
    def self.verify_webhook(request, secret: configuration.webhook_secret, now: Time.now, tolerance: 300)
      headers = {}
      %w[avatcado vatly].product(%w[signature timestamp event delivery-id]).each do |prefix, field|
        name = "x-#{prefix}-#{field}"
        value = request.get_header("HTTP_#{name.tr("-", "_").upcase}")
        headers[name] = value unless value.nil?
      end
      Avatcado::Webhook.verify(body: request.raw_post, headers:, secret:, now:, tolerance:)
    end

    # Scope a client to the current Rails execution context and restore the
    # previous value on normal returns, exceptions and nested blocks.
    def self.with_client(client)
      unless client.respond_to?(:vat) && client.respond_to?(:eori)
        raise ConfigurationError, "Expected an Avatcado client"
      end
      state = ActiveSupport::IsolatedExecutionState
      previous = state[CLIENT_KEY]
      state[CLIENT_KEY] = client
      begin
        yield client
      ensure
        previous ? state[CLIENT_KEY] = previous : state.delete(CLIENT_KEY)
      end
    end
  end
end
