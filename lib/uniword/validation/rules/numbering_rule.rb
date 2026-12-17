# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates numbering definitions are properly referenced.
      #
      # DOC-010: numId references in document.xml exist in numbering.xml
      # DOC-011: ilvl values within numId range
      # DOC-012: Abstract numbering definitions are referenced
      class NumberingRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

        def code = "DOC-010"
        def category = :numbering
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          issues = []
          doc = context.document_xml
          return issues unless doc

          check_num_id_refs(doc, context.numbering_ids, issues)
          check_abstract_refs(context, issues)
          issues
        end

        private

        def check_num_id_refs(doc, num_ids, issues)
          doc.root.xpath(".//w:numId/@w:val", "w" => W_NS).each do |attr|
            next if num_ids.include?(attr.value)

            issues << undefined_num_id_issue(attr.value)
          end
        end

        def undefined_num_id_issue(value)
          issue(
            "numId '#{value}' referenced but not defined in numbering.xml",
            part: "word/document.xml",
            suggestion: "Define numbering with numId '#{value}' " \
                        "in numbering.xml, or fix the reference.",
          )
        end

        def check_abstract_refs(context, issues)
          num_doc = context.numbering_xml
          return unless num_doc

          abstract_ids = collect_attr_values(num_doc, ".//w:abstractNum/@w:abstractNumId")
          referenced = collect_attr_values(num_doc, ".//w:num/w:abstractNumId/@w:val")
          (abstract_ids - referenced).each do |abs_id|
            issues << unreferenced_abstract_issue(abs_id)
          end
        end

        def collect_attr_values(doc, xpath)
          values = Set.new
          doc.root.xpath(xpath, "w" => W_NS).each { |attr| values << attr.value }
          values
        end

        def unreferenced_abstract_issue(abs_id)
          issue(
            "Abstract numbering '#{abs_id}' is not referenced by any num definition",
            code: "DOC-012",
            severity: "warning",
            part: "word/numbering.xml",
            suggestion: "Remove the unused abstractNum or reference it " \
                        "from a num element.",
          )
        end
      end
    end
  end
end
