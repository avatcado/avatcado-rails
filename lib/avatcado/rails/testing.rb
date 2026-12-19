# frozen_string_literal: true

require "avatcado-rails"
require "avatcado/testing"

module Avatcado
  module Rails
    # Include in Minitest or RSpec. Expectations are verified when a block returns.
    module TestHelper
      def with_avatcado
        Avatcado::Testing.mock do |mock|
          Avatcado::Rails.with_client(mock.client) { yield mock }
        end
      end
    end
  end
end
