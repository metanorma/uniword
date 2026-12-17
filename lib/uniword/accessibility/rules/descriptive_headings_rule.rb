# frozen_string_literal: true

module Uniword
  module Accessibility
    module Rules
      # Descriptive Headings Rule - WCAG 2.4.6 Headings and Labels
      #
      # Responsibility: Check that headings are descriptive
      # Single Responsibility: Heading descriptiveness validation only
      #
      # WCAG 2.4.6 Level AA: Headings and labels describe topic or purpose
      class DescriptiveHeadingsRule < AccessibilityRule
        GENERIC_HEADINGS = %w[heading section part introduction conclusion].freeze

        # Check document headings for descriptiveness
        #
        # @param document [Document] Document to check
        # @return [Array<AccessibilityViolation>] Found violations
        def check(document)
          return [] unless @config[:check_descriptiveness]

          extract_headings(document).each_with_index.flat_map do |heading, index|
            heading_violations(heading, index)
          end
        end

        private

        def heading_violations(heading, index)
          text = extract_heading_text(heading[:paragraph])
          violations = []
          violations << short_heading_violation(heading, index, text) if short_heading?(text)
          violations << generic_heading_violation(heading, index, text) if generic_heading?(text)
          violations
        end

        def short_heading?(text)
          text && @config[:min_heading_length] &&
            text.length < @config[:min_heading_length]
        end

        def generic_heading?(text)
          text && GENERIC_HEADINGS.any?(text.downcase)
        end

        def short_heading_violation(heading, index, text)
          create_violation(
            message: "Heading #{index + 1} is too short to be descriptive: '#{text}'",
            element: heading[:paragraph],
            severity: @config[:severity] || :warning,
            suggestion: @config[:suggestion] ||
              "Use descriptive headings that clearly describe content",
          )
        end

        def generic_heading_violation(heading, index, text)
          create_violation(
            message: "Heading #{index + 1} is too generic: '#{text}'",
            element: heading[:paragraph],
            severity: :warning,
            suggestion: "Make headings specific to the content they describe",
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

        def extract_heading_level(paragraph)
          style_str = paragraph.style.to_s
          match = style_str.match(/(\d+)/)
          match ? match[1].to_i : 1
        end

        # Extract text from heading paragraph
        #
        # @param paragraph [Paragraph] Paragraph to extract from
        # @return [String, nil] Heading text
        def extract_heading_text(paragraph)
          if paragraph.is_a?(Lutaml::Model::Serializable) && paragraph.class.attributes.key?(:text)
            paragraph.text
          elsif paragraph.is_a?(Lutaml::Model::Serializable) && paragraph.class.attributes.key?(:runs)
            paragraph.runs.map(&:text_string).join
          end
        end
      end
    end
  end
end
