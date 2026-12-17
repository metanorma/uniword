# frozen_string_literal: true

module Uniword
  module Accessibility
    module Rules
      # Table Headers Rule - WCAG 1.3.1 Info and Relationships
      #
      # Responsibility: Check that tables have proper headers
      # Single Responsibility: Table header validation only
      #
      # WCAG 1.3.1 Level A: Data tables must have headers
      class TableHeadersRule < AccessibilityRule
        # Check document tables for headers
        #
        # @param document [Document] Document to check
        # @return [Array<AccessibilityViolation>] Found violations
        def check(document)
          violations = []
          document.tables.each_with_index do |table, index|
            violations << missing_header_violation(table, index) unless header_row?(table)
            violations << missing_caption_violation(table, index) if caption_missing?(table)
          end
          violations
        end

        private

        def header_row?(table)
          table.rows.first&.header?
        end

        def caption_missing?(table)
          @config[:require_caption] && !table_has_caption?(table)
        end

        def missing_header_violation(table, index)
          create_violation(
            message: "Table #{index + 1} missing header row",
            element: table,
            severity: @config[:severity] || :error,
            suggestion: @config[:suggestion] ||
              "Mark first row as header: table.rows.first.header = true",
          )
        end

        def missing_caption_violation(table, index)
          create_violation(
            message: "Table #{index + 1} missing caption",
            element: table,
            severity: :warning,
            suggestion: "Add table caption to describe the data presented",
          )
        end

        # Check if table has caption
        #
        # @param table [Table] Table to check
        # @return [Boolean] True if caption exists
        def table_has_caption?(table)
          # Tables may have a caption property or title
          table.is_a?(Lutaml::Model::Serializable) &&
            table.class.attributes.key?(:caption) &&
            !table.caption.to_s.strip.empty?
        end
      end
    end
  end
end
