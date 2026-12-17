# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates font references.
      #
      # DOC-070: Fonts referenced in document.xml exist in fontTable.xml
      # DOC-071: Panose signatures present for non-symbol fonts
      class FontsRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        FONT_ATTRIBUTE_XPATHS = %w[
          .//w:rFonts/@w:ascii .//w:rFonts/@w:hAnsi .//w:rFonts/@w:eastAsia
        ].freeze

        def code = "DOC-070"
        def category = :fonts
        def severity = "notice"

        def applicable?(context)
          context.part_exists?("word/document.xml") &&
            context.part_exists?("word/fontTable.xml")
        end

        def check(context)
          doc = context.document_xml
          return [] unless doc

          ft = context.font_table_xml
          return [] unless ft

          defined_fonts = font_names(ft.root, ".//w:font/@w:name")
          referenced = referenced_font_names(doc.root)
          (referenced - defined_fonts).map { |font| missing_font_issue(font) }
        end

        private

        def font_names(root, xpath)
          names = Set.new
          root.xpath(xpath, "w" => W_NS).each { |attr| names << attr.value }
          names
        end

        def referenced_font_names(root)
          FONT_ATTRIBUTE_XPATHS.each_with_object(Set.new) do |xpath, names|
            names.merge(font_names(root, xpath))
          end
        end

        def missing_font_issue(font)
          issue(
            "Font '#{font}' referenced but not in fontTable.xml",
            part: "word/document.xml",
            suggestion: "The font may render incorrectly. Add it to " \
                        "fontTable.xml or substitute with an available font.",
          )
        end
      end
    end
  end
end
