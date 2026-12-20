# frozen_string_literal: true

module Avatcado
  module Rails
    class ConfigurationError < StandardError; end
    class DisabledError < StandardError; end

    # Application settings are evaluated once, after config/initializers.
    class Configuration
      include Avatcado::Sensitive

      attr_accessor :enabled, :timeout, :total_timeout, :max_retry_delay, :retries, :notifications
      attr_writer :api_key, :client, :webhook_secret, :transport

      def initialize
        @enabled = false
        @timeout = 10
        @total_timeout = 30
        @max_retry_delay = 5
        @retries = 0
        @notifications = true
        @api_key = @client = @webhook_secret = @transport = nil
      end

      def enabled? = @enabled

      def client
        raise DisabledError, "Avatcado remote checks are disabled" unless enabled?
        raise ConfigurationError, "Avatcado initialization has not finished" unless frozen?
        @client
      end

      def webhook_secret
        @webhook_secret || raise(ConfigurationError, "Configure an Avatcado webhook secret")
      end

      def finalize!
        return self if frozen?
        unless [@enabled, @notifications].all? { |value| [true, false].include?(value) }
          raise ConfigurationError, "Use a Boolean for enabled and notifications"
        end
        unless @webhook_secret.nil? || (@webhook_secret.is_a?(String) && !@webhook_secret.strip.empty?)
          raise ConfigurationError, "Invalid Avatcado webhook secret"
        end
        @webhook_secret = @webhook_secret&.dup&.freeze
        @client = resolve_client if enabled?
        @api_key = @transport = nil
        freeze
      end

      private

      def resolve_client
        unless @client.nil?
          unless @client.respond_to?(:vat) && @client.respond_to?(:eori)
            raise ConfigurationError, "Expected an Avatcado client"
          end
          return @client
        end
        unless @transport.nil? || @transport.respond_to?(:call)
          raise ConfigurationError, "Expected a callable Avatcado transport"
        end
        Avatcado::Client.new(api_key: @api_key, timeout: @timeout, total_timeout: @total_timeout, retries: @retries,
                             max_retry_delay: @max_retry_delay, transport: @transport || Avatcado::HTTP::Transport.new,
                             on_attempt: @notifications ? method(:instrument) : nil)
      rescue Avatcado::ConfigurationError
        raise ConfigurationError, "Check the Avatcado key and HTTP settings", cause: nil
      end

      def instrument(attempt)
        ActiveSupport::Notifications.instrument("request.avatcado",
          method: attempt.method, path: attempt.path, status: attempt.status, code: attempt.code,
          number: attempt.number, elapsed: attempt.elapsed, will_retry: attempt.will_retry?)
      end
    end
  end
end
