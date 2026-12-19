# frozen_string_literal: true

module Avatcado
  module Rails
    class Railtie < ::Rails::Railtie
      config.avatcado = Configuration.new

      initializer "avatcado.configure", after: :load_config_initializers do |app|
        app.config.avatcado.finalize!
        app.config.filter_parameters |= %i[vat_number vat_numbers eori_number requester_vat_number signing_secret
                                           avatcado_api_key avatcado_webhook_secret avatcado_signature vatly_signature
                                           x-avatcado-signature x-vatly-signature]
      end
    end
  end
end
