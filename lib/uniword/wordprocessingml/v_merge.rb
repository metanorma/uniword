# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # Vertical cell merge. An omitted value means continuation.
    class VMerge < Lutaml::Model::Serializable
      attribute :value, :string

      xml do
        element "vMerge"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML
        map_attribute "val", to: :value, render_nil: false
      end
    end
  end
end
