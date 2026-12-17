# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates that section properties exist with required children.
      #
      # DOC-104: sectPr exists with pgSz and pgMar
      # Validity rule: R11
      class SectionPropertiesRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

        def code = "DOC-104"
        def validity_rule = "R11"
        def description = "Document body must have sectPr with pgSz and pgMar"
        def category = :structure
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          issues = []
          doc = context.document_xml
          return issues unless doc

          body = doc.root.at_xpath("//w:body", "w" => W_NS)
          return issues << missing_body_issue unless body

          check_section(body, issues)
          issues
        end

        private

        def missing_body_issue
          issue("Document missing w:body element", part: "word/document.xml")
        end

        def missing_sect_pr_issue
          issue(
            "Document body missing w:sectPr element",
            part: "word/document.xml",
            suggestion: "Add a w:sectPr with w:pgSz and w:pgMar " \
                        "to the end of w:body.",
          )
        end

        def check_section(body, issues)
          sect_pr = body.at_xpath("w:sectPr", "w" => W_NS)
          unless sect_pr
            issues << missing_sect_pr_issue
            return
          end

          check_section_children(sect_pr, issues)
        end

        def check_section_children(sect_pr, issues)
          check_child(sect_pr, issues, "w:pgSz",
                      "Section properties missing w:pgSz",
                      "Add <w:pgSz w:w=\"12240\" w:h=\"15840\"/>.")
          check_child(sect_pr, issues, "w:pgMar",
                      "Section properties missing w:pgMar",
                      "Add <w:pgMar w:top=\"1440\" w:right=\"1440\" " \
                      "w:bottom=\"1440\" w:left=\"1440\"/>.")
        end

        def check_child(sect_pr, issues, tag, message, suggestion)
          return if sect_pr.at_xpath(tag, "w" => W_NS)

          issues << issue(
            message,
            part: "word/document.xml",
            suggestion: suggestion,
          )
        end
      end
    end
  end
end
