# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # Level text format
    #
    # Generated from OOXML schema: wordprocessingml.yml
    # Hand-edited: empty w:val must round-trip (#280).
    # Element: <w:lvlText>
    class LvlText < Lutaml::Model::Serializable
      attribute :val, :string

      xml do
        element "lvlText"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML

        map_attribute "val", to: :val, render_nil: true, render_empty: true
      end
    end
  end
end
