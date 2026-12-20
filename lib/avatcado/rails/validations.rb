# frozen_string_literal: true

module Avatcado
  module Rails
    # Include this module explicitly in an Active Model or Active Record class.
    module Validations
      class RegistrationValidator < ActiveModel::EachValidator
        MESSAGES = {
          malformed: "has an invalid format",
          unsupported: "has an unsupported country",
          not_registered: "is not registered",
          review_required: "requires a fresh registration check"
        }.freeze

        def check_validity!
          common = %i[allow_nil allow_blank strict message remote if unless on except_on]
          choices = common + (options[:remote] == true ? [:client, :cache] + remote_options : [])
          raise ArgumentError, "Unknown Avatcado validator option" unless (options.keys - choices).empty?
          if options.key?(:remote) && ![true, false].include?(options[:remote])
            raise ArgumentError, "Use true or false for remote"
          end
          %i[cache fallback].each do |name|
            unless [nil, true, false].include?(options[name])
              raise ArgumentError, "Use true, false or nil for cache and fallback"
            end
          end
        end

        def validate_each(record, attribute, value)
          local = format_status(value)
          return reject(record, attribute, local) unless local == :recognized
          return unless options[:remote]

          client = options.key?(:client) ? resolve(options.fetch(:client), record) : Avatcado::Rails.client
          unless client.respond_to?(:vat) && client.respond_to?(:eori)
            raise ConfigurationError, "The selected Avatcado client is unavailable"
          end
          # Resolve tenant settings outside the rescue. Errors in a resolver
          # are unrelated to the registration number supplied by the customer.
          service, params = lookup(client, record, value)
          begin
            response = service.validate(**params)
          rescue Avatcado::InvalidRequestError => e
            raise unless e.code == malformed_code
            return reject(record, attribute, :malformed)
          end
          valid = response.data.valid?
          meta = response.meta
          fresh = meta.cached? == false && meta.stale? == false && meta.source_status == "live" &&
                  !meta.source.to_s.strip.empty?
          if !fresh || ![true, false].include?(valid)
            reject(record, attribute, :review_required)
          elsif valid == false
            reject(record, attribute, :not_registered)
          end
        end

        private

        def remote_options = []

        def resolve(value, record)
          value.respond_to?(:call) ? value.call(record) : value
        end

        def reject(record, attribute, kind)
          details = { message: options.fetch(:message, MESSAGES.fetch(kind)) }
          details[:strict] = options[:strict] if options[:strict]
          record.errors.add(attribute, kind, **details)
        end
      end

      class AvatcadoVatValidator < RegistrationValidator
        private

        def remote_options = %i[requester_vat_number fallback]
        def format_status(value) = Avatcado::Format.vat(value)
        def malformed_code = "invalid_vat_format"

        def lookup(client, record, value)
          [client.vat, { vat_number: value, requester_vat_number: resolve(options[:requester_vat_number], record),
                         cache: options[:cache], fallback: options[:fallback] }]
        end
      end

      class AvatcadoEoriValidator < RegistrationValidator
        private

        def format_status(value) = Avatcado::Format.eori(value)
        def malformed_code = "invalid_eori_format"

        def lookup(client, _record, value)
          [client.eori, { eori_number: value, cache: options[:cache] }]
        end
      end
    end
  end
end
