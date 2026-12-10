# frozen_string_literal: true

require "administrate/field/select"

module Administrate
  module Field
    class Enum < Administrate::Field::Select
      def selectable_options
        enum_values.map { |value| [enum_label(value), value] }
      end

      def to_s
        enum_label(data)
      end

      private

      def enum_values
        resource.class.defined_enums.fetch(attribute.to_s).keys
      end

      def enum_label(value)
        key = "#{resource.class.model_name.i18n_key}.#{attribute.to_s.pluralize}.#{value}"

        I18n.t(key, scope: "activerecord.attributes", default: value.to_s.humanize)
      end
    end
  end
end
