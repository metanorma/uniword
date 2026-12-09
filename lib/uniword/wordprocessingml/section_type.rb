# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # Specifies how a section starts, such as on the next odd page.
    class SectionType < Lutaml::Model::Serializable
      attribute :val, :string

      xml do
        element "type"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML

        map_attribute "val", to: :val
      end
    end
  end
end
