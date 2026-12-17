# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates header and footer references.
      #
      # DOC-030: headerReference/footerReference targets exist in ZIP
      # DOC-031: headerReference/footerReference type is valid
      class HeadersFootersRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        R_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

        VALID_TYPES = %w[default first even].freeze

        def code = "DOC-030"
        def category = :headers_footers
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          issues = []
          doc = context.document_xml
          return issues unless doc

          rels_by_id = context.relationships.to_h { |r| [r[:id], r] }
          check_references(doc, "header", rels_by_id, context, issues)
          check_references(doc, "footer", rels_by_id, context, issues)
          issues
        end

        def check_references(doc, kind, rels_by_id, context, issues)
          doc.root.xpath(".//w:#{kind}Reference", "w" => W_NS).each do |ref|
            check_reference(ref, kind, rels_by_id, context, issues)
          end
        end

        private

        def check_reference(ref, kind, rels_by_id, context, issues)
          rid = reference_id(ref)
          return unless rid

          rel = rels_by_id[rid]
          unless rel
            issues << missing_relationship_issue(kind, rid)
            return
          end

          check_target(kind, rel, context, issues)
          check_type(ref, kind, issues)
        end

        def reference_id(ref)
          ref["#{R_NS[%r{/([^/]+)$}]}:id"] ||
            ref.attributes.find { |a| a.name == "id" }&.value
        end

        def missing_relationship_issue(kind, rid)
          issue(
            "#{kind} reference r:id='#{rid}' not found in relationships",
            part: "word/document.xml",
            suggestion: "Add a relationship for r:id='#{rid}' in " \
                        "word/_rels/document.xml.rels.",
          )
        end

        def check_target(kind, rel, context, issues)
          target = rel[:target]
          target_path = target.start_with?("/") ? target[1..] : "word/#{target}"
          return if context.part_exists?(target_path)

          issues << issue(
            "#{kind.capitalize} target '#{target_path}' not found in package",
            part: "word/document.xml",
            suggestion: "Create '#{target_path}' or fix the relationship target.",
          )
        end

        def check_type(ref, kind, issues)
          type_attr = ref.attributes.find { |a| a.name == "type" }
          return unless type_attr && !VALID_TYPES.include?(type_attr.value)

          issues << issue(
            "#{kind.capitalize} reference has invalid type '#{type_attr.value}'",
            code: "DOC-031",
            severity: "warning",
            part: "word/document.xml",
            suggestion: "Valid types are: #{VALID_TYPES.join(', ')}.",
          )
        end
      end
    end
  end
end
