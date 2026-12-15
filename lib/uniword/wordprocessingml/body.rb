# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # Document body - main content container
    #
    # Generated from OOXML schema: wordprocessingml.yml
    # Element: <w:body>
    class Body < Lutaml::Model::Serializable
      ELEMENT_TAGS = %w[p tbl sdt bookmarkStart bookmarkEnd].freeze

      attribute :paragraphs, Paragraph, collection: true, initialize_empty: true
      attribute :tables, Table, collection: true, initialize_empty: true
      attribute :section_properties, SectionProperties
      attribute :structured_document_tags, StructuredDocumentTag, collection: true,
                                                                  initialize_empty: true
      attribute :bookmark_starts, BookmarkStart, collection: true,
                                                 initialize_empty: true
      attribute :bookmark_ends, BookmarkEnd, collection: true,
                                             initialize_empty: true

      xml do
        element "body"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML
        mixed_content

        map_element "p", to: :paragraphs, render_nil: false
        map_element "tbl", to: :tables, render_nil: false
        map_element "sectPr", to: :section_properties, render_nil: false
        map_element "sdt", to: :structured_document_tags, render_nil: false
        map_element "bookmarkStart", to: :bookmark_starts, render_nil: false
        map_element "bookmarkEnd", to: :bookmark_ends, render_nil: false
      end

      # Get all elements in body, in document order.
      #
      # Walks `element_order` (populated by lutaml-model when mixed_content
      # is parsed) and dispatches each tag to its typed collection —
      # `p` -> paragraphs, `tbl` -> tables, `sdt` -> structured_document_tags,
      # `bookmarkStart` -> bookmark_starts, `bookmarkEnd` -> bookmark_ends,
      # `sectPr` -> section_properties. Whitespace/comment entries are
      # skipped. Elements not represented in `element_order` are appended
      # at the end in collection order (the only order available when
      # `element_order` is empty or nil).
      #
      # @return [Array] Block-level content in document order
      def elements
        return concatenate_typed_collections if element_order.nil? || element_order.empty?

        counters = Hash.new(0)
        result = []
        element_order.each do |entry|
          add_ordered_element(result, entry.name, counters)
        end
        append_remaining_elements(result, counters)
        append_section_properties(result)
        result
      end

      def add_ordered_element(result, name, counters)
        if ELEMENT_TAGS.include?(name)
          append_indexed_element(result, name, counters)
        elsif name == "sectPr"
          result << section_properties if section_properties
        end
      end

      def append_indexed_element(result, name, counters)
        collection = collection_for(name)
        index = counters[name]
        return unless collection && index < collection.size

        result << collection[index]
        counters[name] = index + 1
      end

      def collection_for(name)
        case name
        when "p" then paragraphs
        when "tbl" then tables
        when "sdt" then structured_document_tags
        when "bookmarkStart" then bookmark_starts
        when "bookmarkEnd" then bookmark_ends
        end
      end

      def append_remaining_elements(result, counters)
        ELEMENT_TAGS.each do |name|
          collection = collection_for(name)
          next unless collection && counters[name] < collection.size

          result.concat(collection[counters[name]..])
        end
      end

      def append_section_properties(result)
        return unless section_properties
        return if element_order.any? { |e| e.name == "sectPr" }

        result << section_properties
      end

      # Override to_xml to sync element_order with actual paragraphs/tables/SDTs.
      # When Body is deserialized from XML, lutaml-model stores original
      # elements in element_order. Programmatically added paragraphs/tables/SDTs
      # are in the arrays but not in element_order, so they'd be dropped.
      # This ensures all current paragraphs, tables, and SDTs are represented.
      #
      # NOTE: lutaml-model's compiled serializer may bypass this override
      # when Body is serialized as a child of DocumentRoot. The
      # sync_element_order method is also called from DocumentRoot#to_xml.
      def to_xml(options = {})
        sync_element_order
        super
      end

      # Sync element_order with actual paragraphs/tables/SDTs.
      # Called before serialization to ensure programmatically added elements
      # are included. Also called from DocumentRoot#to_xml since
      # lutaml-model may bypass Body#to_xml when Body is a child element.
      def sync_element_order_for_serialization
        sync_element_order
      end

      # Record a programmatically-added element in element_order.
      # Called by DocumentBuilder to preserve insertion order when
      # interleaving paragraphs, tables, and SDTs.
      def append_to_element_order(element_name)
        entry = Lutaml::Xml::Element.new("Element", element_name)
        self.element_order = if element_order.nil? || element_order.empty?
                               [entry]
                             else
                               element_order + [entry]
                             end
      end

      private

      def concatenate_typed_collections
        result = []
        result.concat(paragraphs || [])
        result.concat(structured_document_tags || [])
        result.concat(tables || [])
        result << section_properties if section_properties
        result
      end

      def sync_element_order
        return if element_order.nil? || element_order.empty?

        # lutaml-model freezes element_order after XML parsing.
        # Build a mutable copy to append missing elements.
        new_entries = missing_element_entries
        if missing_section_properties?
          new_entries << Lutaml::Xml::Element.new("Element", "sectPr")
        end

        # Replace frozen array with mutable copy containing new entries
        self.element_order = element_order + new_entries unless new_entries.empty?
      end

      def missing_element_entries
        ELEMENT_TAGS.flat_map do |tag|
          missing = collection_for(tag).size - element_order.count { |e| e.name == tag }
          entries = []
          missing.times { entries << Lutaml::Xml::Element.new("Element", tag) }
          entries
        end
      end

      def missing_section_properties?
        section_properties && element_order.none? { |e| e.name == "sectPr" }
      end
    end
  end
end
