# frozen_string_literal: true

require "zip"

module Uniword
  module Validation
    module Rules
      # Validates relationship integrity: rId references resolve to real parts.
      #
      # DOC-108: All rId references in XML parts must have matching
      # Relationship entries, and targets must exist in the ZIP.
      # Validity rule: R6
      class RelationshipIntegrityRule < Base
        R_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        RELS_NS = "http://schemas.openxmlformats.org/package/2006/relationships"

        def code = "DOC-108"
        def validity_rule = "R6"

        def description
          "All rId references must resolve through .rels files to existing parts"
        end

        def category = :relationships
        def severity = "error"

        def applicable?(context)
          context.part_exists?("[Content_Types].xml")
        end

        def check(context)
          issues = []

          check_document_rels(context, issues)
          check_package_rels(context, issues)

          issues
        end

        private

        def check_document_rels(context, issues)
          check_rels(context, issues, "word/_rels/document.xml.rels",
                     "word/", "Relationship")
        end

        def check_package_rels(context, issues)
          check_rels(context, issues, "_rels/.rels", "",
                     "Package relationship")
        end

        def check_rels(context, issues, rels_part, base, label)
          entries = context.zip_entries.to_set
          context.relationships(rels_part).each do |rel|
            next if rel[:target_mode] == "External"

            target = rel[:target]
            next unless target

            resolved = resolve_target(target, base)
            next if entries.include?(resolved)

            issues << missing_target_issue(rel, rels_part, label, resolved)
          end
        end

        def resolve_target(target, base)
          return target.delete_prefix("/") if target.start_with?("/")

          "#{base}#{target}"
        end

        def missing_target_issue(rel, rels_part, label, resolved)
          issue(
            "#{label} #{rel[:id]} target '#{rel[:target]}' " \
            "(resolved: '#{resolved}') not found in ZIP",
            part: rels_part,
            suggestion: "Add the missing part or remove the relationship.",
          )
        end
      end
    end
  end
end
