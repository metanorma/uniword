# frozen_string_literal: true

module Uniword
  module Builder
    # Mixin for builders that support border configuration.
    #
    # Expects the including class to implement #ensure_properties
    # returning the properties object that has a #borders accessor.
    module HasBorders
      BORDER_SIDES = %i[top bottom left right between bar].freeze

      def borders(**sides)
        props = ensure_properties
        props.borders ||= Properties::Borders.new
        sides.each do |side, value|
          next unless BORDER_SIDES.include?(side)

          props.borders.method(:"#{side}=").call(border_from(value))
        end
        self
      end

      private

      def border_from(value)
        return Properties::Border.new(**value) if value.is_a?(Hash)

        Properties::Border.new(color: value, style: "single", size: 4)
      end
    end
  end
end
