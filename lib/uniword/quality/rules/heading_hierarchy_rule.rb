# frozen_string_literal: true

module Uniword
  module Quality
    # Checks that headings follow proper hierarchical structure.
    #
    # Responsibility: Validate heading level sequence and hierarchy.
    # Single Responsibility - only checks heading hierarchy.
    #
    # Validates:
    # - Headings don't skip levels (e.g., H1 -> H3)
    # - Heading levels don't exceed maximum
    # - Document structure follows logical hierarchy
    #
    # @example Configuration
    #   heading_hierarchy:
    #     enabled: true
    #     max_level: 6
    #     require_sequential: true
    class HeadingHierarchyRule < QualityRule
      HEADING_PATTERN = /^heading\s*(\d+)$/i

      def initialize(config = {})
        super
        @max_level = @config[:max_level] || 6
        @require_sequential = @config.fetch(:require_sequential, true)
      end

      # Check document for heading hierarchy violations
      #
      # @param document [Document] The document to check
      # @return [Array<QualityViolation>] List of violations found
      def check(document)
        violations = []
        previous_level = 0
        document.paragraphs.each_with_index do |para, index|
          level = extract_heading_level(para)
          next unless level

          append_heading_violations(violations, para, index, level, previous_level)
          previous_level = level
        end
        violations
      end

      private

      def append_heading_violations(violations, para, index, level, previous_level)
        if level > @max_level
          violations << max_level_violation(para, index, level)
        end
        if sequential_violation?(level, previous_level)
          violations << sequence_violation(para, index, level, previous_level)
        end
      end

      def sequential_violation?(level, previous_level)
        @require_sequential && previous_level.positive? && level > previous_level + 1
      end

      def max_level_violation(para, index, level)
        create_violation(
          severity: :error,
          message: "Heading level #{level} exceeds maximum allowed level #{@max_level}",
          location: "Paragraph #{index + 1}",
          element: para,
        )
      end

      def sequence_violation(para, index, level, previous_level)
        create_violation(
          severity: :warning,
          message: "Heading level skips from #{previous_level} to #{level} " \
                   "(expected #{previous_level + 1} or less)",
          location: "Paragraph #{index + 1}",
          element: para,
        )
      end

      # Extract heading level from paragraph style
      #
      # @param paragraph [Paragraph] The paragraph to check
      # @return [Integer, nil] Heading level (1-9) or nil if not a heading
      def extract_heading_level(paragraph)
        style_name = paragraph.style
        return nil unless style_name

        match = style_name.to_s.match(HEADING_PATTERN)
        match ? match[1].to_i : nil
      end
    end
  end
end
