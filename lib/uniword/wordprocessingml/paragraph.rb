# frozen_string_literal: true

require "lutaml/model"
require "omml"

module Uniword
  module Wordprocessingml
    # Paragraph - block-level text element
    #
    # Generated from OOXML schema: wordprocessingml.yml
    # Element: <w:p>
    class Paragraph < Lutaml::Model::Serializable
      attribute :properties, ParagraphProperties
      attribute :runs, Run, collection: true, initialize_empty: true
      attribute :insertions, Insertion, collection: true, initialize_empty: true
      attribute :deletions, Deletion, collection: true, initialize_empty: true
      attribute :hyperlinks, Hyperlink, collection: true, initialize_empty: true
      attribute :bookmark_starts, BookmarkStart, collection: true, initialize_empty: true
      attribute :bookmark_ends, BookmarkEnd, collection: true, initialize_empty: true
      attribute :field_chars, FieldChar, collection: true, initialize_empty: true
      attribute :instr_text, InstrText, collection: true, initialize_empty: true
      attribute :comment_range_starts, CommentRangeStart, collection: true, initialize_empty: true
      attribute :comment_range_ends, CommentRangeEnd, collection: true, initialize_empty: true
      attribute :comment_references, CommentReference, collection: true, initialize_empty: true
      attribute :alternate_content, AlternateContent, default: nil
      attribute :sdts, StructuredDocumentTag, collection: true, initialize_empty: true
      # OMML math content from the omml gem. The element name (`<m:oMath>`)
      # is supplied by the parent mapping; CTOMath is the schema type that
      # carries the actual math tree.
      attribute :o_math_paras, "Omml::Models::OMathPara", collection: true, initialize_empty: true
      attribute :o_maths, "Omml::Models::CTOMath", collection: true, initialize_empty: true
      attribute :proof_errors, ProofErr, collection: true, initialize_empty: true
      attribute :simple_fields, SimpleField, collection: true, initialize_empty: true

      # Pattern 0: Revision tracking attributes (rsid)
      attribute :rsid_r, :string          # Revision ID for paragraph creation
      attribute :rsid_r_default, :string  # Default revision ID
      attribute :rsid_p, :string          # Revision ID for properties
      attribute :rsid_r_pr, :string       # Revision ID for run properties
      attribute :rsid_del, :string        # Revision ID for deletion
      # Pattern 0: W14 namespace typed attributes
      attribute :para_id, W14ParaId          # Paragraph ID (w14:paraId)
      attribute :text_id, W14TextId          # Text ID (w14:textId)

      # Non-serialized runtime reference to parent document for style inheritance
      # This allows runs to access styles_configuration for style property resolution
      attr_accessor :parent_document

      xml do
        element "p"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML
        mixed_content

        # W14 namespace attributes first (matches Word output order)
        map_attribute "paraId", to: :para_id, render_nil: false
        map_attribute "textId", to: :text_id, render_nil: false
        # Revision tracking attributes
        map_attribute "rsidR", to: :rsid_r, render_nil: false
        map_attribute "rsidRDefault", to: :rsid_r_default, render_nil: false
        map_attribute "rsidP", to: :rsid_p, render_nil: false
        map_attribute "rsidRPr", to: :rsid_r_pr, render_nil: false
        map_attribute "rsidDel", to: :rsid_del, render_nil: false

        map_element "pPr", to: :properties, render_nil: false
        map_element "r", to: :runs, render_nil: false
        map_element "ins", to: :insertions, render_nil: false
        map_element "del", to: :deletions, render_nil: false
        map_element "hyperlink", to: :hyperlinks, render_nil: false
        map_element "bookmarkStart", to: :bookmark_starts, render_nil: false
        map_element "bookmarkEnd", to: :bookmark_ends, render_nil: false
        map_element "fldChar", to: :field_chars, render_nil: false
        map_element "instrText", to: :instr_text, render_nil: false
        map_element "commentRangeStart", to: :comment_range_starts, render_nil: false
        map_element "commentRangeEnd", to: :comment_range_ends, render_nil: false
        map_element "commentReference", to: :comment_references, render_nil: false
        map_element "AlternateContent", to: :alternate_content, render_nil: false
        map_element "sdt", to: :sdts, render_nil: false
        # oMathPara from MathML namespace - the target class declares its namespace
        map_element "oMathPara", to: :o_math_paras, render_nil: false
        # Inline oMath (without oMathPara wrapper). The element name "oMath"
        # comes from this mapping; the underlying type is omml gem's CTOMath.
        map_element "oMath", to: :o_maths, render_nil: false
        # Proofing errors
        map_element "proofErr", to: :proof_errors, render_nil: false
        map_element "fldSimple", to: :simple_fields, render_nil: false
      end

      # Get paragraph text
      #
      # Insertion runs are live content and included, in document
      # order; deletion runs are deleted content and excluded.
      #
      # @return [String] Combined text from runs and insertions
      def text
        text_sources.map do |source|
          source.is_a?(Insertion) ? source.text : run_text(source)
        end.join
      end

      # Runs and insertions in document order when element_order is
      # available; typed collections in declaration order otherwise.
      #
      # @return [Array<Run, Insertion>]
      def text_sources
        order = element_order
        return runs + insertions if order.nil? || order.empty?

        runs_left = runs.dup
        insertions_left = insertions.dup
        walked = consume_ordered_sources(order, runs_left, insertions_left)
        walked + runs_left + insertions_left
      end

      def consume_ordered_sources(order, runs_left, insertions_left)
        order.filter_map do |entry|
          case entry.name
          when "r" then runs_left.shift
          when "ins" then insertions_left.shift
          end
        end
      end

      # Extract text from a run or SDT element
      def run_text(run_or_sdt)
        if run_or_sdt.is_a?(StructuredDocumentTag)
          extract_sdt_text(run_or_sdt)
        else
          run_or_sdt.text_string
        end
      end

      # Extract text from SDT content
      def extract_sdt_text(sdt)
        return "" unless sdt.content

        sdt.content.runs.map(&:text_string).join
      end

      def empty?
        text.empty?
      end

      def style
        Array(properties&.style).first
      end

      def alignment
        properties&.alignment
      end

      def each_text_run(&block)
        runs.each(&block)
      end

      def remove!
        runs.clear
      end

      def num_id
        properties&.num_id
      end

      def ilvl
        properties&.ilvl
      end

      def numbering
        return nil unless properties&.num_id

        { num_id: properties.num_id, level: properties.ilvl }
      end

      def numbered?
        properties&.num_id ? true : false
      end

      def accept(visitor)
        visitor.visit_paragraph(self)
      end

      def inspect
        text_preview = text.to_s
        text_preview = "#{text_preview[0, 47]}..." if text_preview.length > 50
        "#<#{self.class} runs=#{runs&.size || 0} text=\"#{text_preview}\">"
      end
    end
  end
end
