# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates that paragraphs have rsid attributes.
      #
      # DOC-109: Paragraphs should have w:rsidR and w:rsidRDefault
      # Validity rule: R12
      class RsidRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

        def code = "DOC-109"
        def validity_rule = "R12"

        def description
          "Paragraphs should have rsidR and rsidRDefault attributes"
        end

        def category = :structure
        def severity = "warning"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          doc = context.document_xml
          return [] unless doc

          paras = doc.root.xpath("//w:body/w:p", "w" => W_NS)
          return [] if paras.empty?

          missing_rsid_issues(paras)
        end

        private

        def missing_rsid_issues(paras)
          total = paras.size
          {
            "w:rsidR" => "Add rsidR attributes to paragraphs for change tracking.",
            "w:rsidRDefault" => "Add rsidRDefault attributes to paragraphs.",
          }.filter_map do |attribute, suggestion|
            next unless missing_count(paras, attribute) == total

            rsid_issue(attribute, total, suggestion)
          end
        end

        def missing_count(paras, attribute)
          paras.count { |para| !para[attribute] }
        end

        def rsid_issue(attribute, total, suggestion)
          issue(
            "No paragraphs have #{attribute} attribute (#{total} paragraphs)",
            part: "word/document.xml",
            severity: "warning",
            suggestion: suggestion,
          )
        end
      end
    end
  end
end
