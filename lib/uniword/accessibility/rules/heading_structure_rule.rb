# frozen_string_literal: true

module Uniword
  module Accessibility
    module Rules
      # Heading Structure Rule - WCAG 1.3.1 Info and Relationships
      #
      # Responsibility: Check proper heading hierarchy
      # Single Responsibility: Heading structure validation only
      #
      # WCAG 1.3.1 Level A: Headings must follow proper hierarchy
      class HeadingStructureRule < AccessibilityRule
        # Check document heading structure
        #
        # @param document [Document] Document to check
        # @return [Array<AccessibilityViolation>] Found violations
        def check(document)
          headings = extract_headings(document)
          return [missing_headings_violation(document)] if missing_headings?(document, headings)

          violations = []
          violations.concat(check_hierarchy(headings)) if @config[:check_hierarchy]
          violations << missing_h1_violation(document) if missing_h1?(headings)
          violations
        end

        private

        def missing_headings?(document, headings)
          headings.empty? && requires_headings?(document)
        end

        def missing_h1?(headings)
          @config[:require_h1] && !has_h1?(headings)
        end

        def missing_headings_violation(document)
          create_violation(
            message: "Document lacks heading structure (#{document.paragraphs.count} paragraphs without headings)",
            element: document,
            severity: :warning,
            suggestion: @config[:suggestion] ||
              "Add headings to structure the content for screen readers",
          )
        end

        def missing_h1_violation(document)
          create_violation(
            message: "Document missing top-level heading (H1)",
            element: document,
            severity: :error,
            suggestion: "Start document with a level 1 heading (H1)",
          )
        end

        # Extract headings from document
        #
        # @param document [Document] Document to extract from
        # @return [Array<Hash>] Headings with level and paragraph
        def extract_headings(document)
          document.paragraphs
            .select { |p| heading_paragraph?(p) }
            .map { |p| { level: extract_heading_level(p), paragraph: p } }
        end

        # Check if paragraph is a heading
        #
        # @param paragraph [Paragraph] Paragraph to check
        # @return [Boolean] True if heading
        def heading_paragraph?(paragraph)
          return false unless paragraph.style

          style_str = paragraph.style.to_s
          style_str.match?(/^Heading\s*\d+$/i) ||
            style_str.match?(/^h\d+$/i)
        end

        # Extract heading level from paragraph
        #
        # @param paragraph [Paragraph] Paragraph to extract from
        # @return [Integer] Heading level
        def extract_heading_level(paragraph)
          match = paragraph.style.to_s.match(/(\d+)/)
          match ? match[1].to_i : 1
        end

        # Check if document requires headings
        #
        # @param document [Document] Document to check
        # @return [Boolean] True if headings required
        def requires_headings?(document)
          min = @config[:min_paragraphs_for_heading] || 5
          document.paragraphs.count >= min
        end

        # Check heading hierarchy
        #
        # @param headings [Array<Hash>] Extracted headings
        # @return [Array<AccessibilityViolation>] Hierarchy violations
        def check_hierarchy(headings)
          violations = []
          previous_level = 0
          headings.each_with_index do |heading, index|
            level = heading[:level]
            if hierarchy_skip?(level, previous_level)
              violations << skip_violation(heading, index, level, previous_level)
            end
            previous_level = level
          end
          violations
        end

        def hierarchy_skip?(level, previous_level)
          @config[:no_level_skipping] && level > previous_level + 1
        end

        def skip_violation(heading, index, level, previous_level)
          create_violation(
            message: "Heading hierarchy skip: Level #{previous_level} to #{level} (heading #{index + 1})",
            element: heading[:paragraph],
            severity: @config[:severity] || :error,
            suggestion: "Headings should increase by one level at a time (e.g., H1 → H2, not H1 → H3)",
          )
        end

        # Check if document has H1
        #
        # @param headings [Array<Hash>] Extracted headings
        # @return [Boolean] True if H1 exists
        def has_h1?(headings)
          headings.any? { |h| h[:level] == 1 }
        end
      end
    end
  end
end
