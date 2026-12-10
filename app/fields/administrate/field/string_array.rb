# frozen_string_literal: true

require "administrate/field/string"

module Administrate
  module Field
    class StringArray < Administrate::Field::String
      def to_s
        Array(data).join(", ")
      end

      def truncate
        to_s[0...truncation_length]
      end
    end
  end
end
