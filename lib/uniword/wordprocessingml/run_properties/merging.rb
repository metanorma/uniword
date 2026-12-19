# frozen_string_literal: true

module Uniword
  module Wordprocessingml
    class RunProperties < Lutaml::Model::Serializable
      # Merge semantics for RunProperties.
      #
      # Provides style-inheritance merging where override properties take
      # precedence over base properties. Uses the model's declared attributes
      # via read_attribute/write_attribute — fully model-driven.
      module Merging
        # Merge with another RunProperties, using self as override.
        #
        # For each declared attribute: if self has a non-default value,
        # use it; otherwise use the other's value.
        #
        # @param base [RunProperties] Base (inherited) properties
        # @return [RunProperties] New merged properties
        def merged_over(base)
          merged = RunProperties.new
          self.class.attributes.each_key do |attr_name|
            merge_attribute(merged, base, attr_name)
          end
          merged
        end

        private

        def merge_attribute(merged, base, attr_name)
          override_val = read_attribute(attr_name)
          base_val = base.read_attribute(attr_name)
          value = override_present?(override_val) ? override_val : base_val
          merged.write_attribute(attr_name, value) if value
        end

        def override_present?(value)
          return false if value.nil?
          # OOXML boolean elements (w:b, w:i, ...) are set by their
          # presence: `<w:b/>` parses to a Bold whose val is the nil
          # default, and that presence is the boolean true. The
          # non-default test below would read the nil default as
          # unset and drop the run's own formatting.
          return true if value.is_a?(Uniword::Properties::BooleanElement)
          return true unless value.is_a?(Lutaml::Model::Serializable)

          value.class.attributes.any? { |k, _| !value.using_default?(k) }
        end
      end
    end
  end
end
