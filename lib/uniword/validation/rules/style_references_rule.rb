# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates style references exist in styles.xml.
      #
      # DOC-001: Style IDs referenced in document.xml exist in styles.xml
      # DOC-002: Default paragraph style exists
      # DOC-003: Style references in numbering.xml exist in styles.xml
      class StyleReferencesRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        DOCUMENT_STYLE_XPATHS = %w[
          .//w:pStyle/@w:val .//w:rStyle/@w:val .//w:tblStyle/@w:val
        ].freeze

        def code = "DOC-001"
        def category = :styles
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/document.xml") &&
            context.part_exists?("word/styles.xml")
        end

        def check(context)
          issues = []
          defined_ids = context.style_ids
          check_document_refs(context, defined_ids, issues)
          check_default_style(context, defined_ids, issues)
          check_numbering_refs(context, defined_ids, issues)
          issues
        end

        private

        def check_document_refs(context, defined_ids, issues)
          doc = context.document_xml
          return unless doc

          referenced = style_references(doc.root, DOCUMENT_STYLE_XPATHS)
          (referenced - defined_ids).each do |style_id|
            issues << undefined_document_style_issue(style_id)
          end
        end

        def style_references(root, xpaths)
          xpaths.each_with_object(Set.new) do |xpath, ids|
            root.xpath(xpath, "w" => W_NS).each { |attr| ids << attr.value }
          end
        end

        def undefined_document_style_issue(style_id)
          issue(
            "Style '#{style_id}' referenced in document.xml but not defined in styles.xml",
            part: "word/document.xml",
            suggestion: "Define style '#{style_id}' in styles.xml, " \
                        "or remove references to it.",
          )
        end

        def check_default_style(context, _defined_ids, issues)
          doc = context.styles_xml
          return unless doc

          return if doc.root.xpath(".//w:style[@w:default='1']",
                                   "w" => W_NS).any?

          issues << missing_default_style_issue
        end

        def missing_default_style_issue
          issue(
            "No default style defined in styles.xml",
            code: "DOC-002",
            severity: "warning",
            part: "word/styles.xml",
            suggestion: "Set w:default='1' on a paragraph style to define " \
                        "the document default.",
          )
        end

        def check_numbering_refs(context, defined_ids, issues)
          doc = context.numbering_xml
          return unless doc

          doc.root.xpath(".//w:pStyle/@w:val", "w" => W_NS).each do |attr|
            next if defined_ids.include?(attr.value)

            issues << undefined_numbering_style_issue(attr.value)
          end
        end

        def undefined_numbering_style_issue(style_id)
          issue(
            "Style '#{style_id}' referenced in numbering.xml but not defined",
            code: "DOC-003",
            severity: "warning",
            part: "word/numbering.xml",
            suggestion: "Define style '#{style_id}' in styles.xml.",
          )
        end
      end
    end
  end
end
