# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # `<w:trackRevisions/>` element in `<w:settings>` — Word's
    # Review → Track Changes toggle.
    #
    # When present (with val true, the default), Word records every
    # edit as a tracked change. When absent, edits are applied silently.
    class TrackChanges < Lutaml::Model::Serializable
      attribute :value, Ooxml::Types::OoxmlBoolean, default: -> { true }

      xml do
        element "trackRevisions"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML

        map_attribute "val", to: :value, render_nil: false,
                             render_default: false
      end
    end
  end
end
