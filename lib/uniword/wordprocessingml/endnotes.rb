# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # Endnotes collection
    #
    # Generated from OOXML schema: wordprocessingml.yml
    # Element: <w:endnotes>
    class Endnotes < Lutaml::Model::Serializable
      attribute :mc_ignorable, Uniword::Ooxml::Types::McIgnorable
      attribute :endnote_entries, Endnote, collection: true,
                                           initialize_empty: true

      xml do
        element "endnotes"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML
        mixed_content

        namespace_scope Uniword::Ooxml::Namespaces::DOCUMENT_PART_SCOPES

        map_attribute "Ignorable", to: :mc_ignorable, render_nil: false
        map_element "endnote", to: :endnote_entries, render_nil: false
      end

      def sync_element_order
        return if element_order.nil? || element_order.empty?

        missing = missing_entry_count
        return unless missing.positive?

        append_missing_entries(missing)
      end

      def to_xml(options = {})
        sync_element_order
        super
      end

      private

      def missing_entry_count
        counts = element_order.each_with_object(Hash.new(0)) do |e, h|
          h[e.name] += 1
        end
        endnote_entries.size - counts["endnote"]
      end

      def append_missing_entries(missing)
        order = Ooxml::ElementOrder.mutable_order(self)
        missing.times do
          order << Lutaml::Xml::Element.new("Element", "endnote")
        end
      end
    end
  end
end
