# frozen_string_literal: true

module Uniword
  module Quality
    # Checks for direct formatting instead of styles.
    #
    # Responsibility: Validate consistent use of styles.
    # Single Responsibility - only checks style consistency.
    #
    # Validates:
    # - Paragraphs use standard styles instead of direct formatting
    # - Direct formatting is used appropriately (if allowed)
    # - Document maintains consistent appearance
    #
    # @example Configuration
    #   style_consistency:
    #     enabled: true
    #     allow_direct_formatting: false
    #     require_standard_styles: true
    class StyleConsistencyRule < QualityRule
      def initialize(config = {})
        super
        @allow_direct_formatting = @config.fetch(:allow_direct_formatting,
                                                 false)
        @require_standard_styles = @config.fetch(:require_standard_styles, true)
      end

      # Check document for style consistency violations
      #
      # @param document [Document] The document to check
      # @return [Array<QualityViolation>] List of violations found
      PARAGRAPH_FORMATTING_PROPERTIES = %i[
        alignment spacing_before spacing_after line_spacing indent_left
        indent_right
      ].freeze

      RUN_FORMATTING_PROPERTIES = %i[bold italic underline font size color].freeze

      def check(document)
        violations = []

        document.paragraphs.each_with_index do |para, index|
          next if para.empty?

          add_direct_formatting_violation(violations, para, index)
          add_run_formatting_violations(violations, para, index) unless @allow_direct_formatting
        end

        violations
      end

      def add_direct_formatting_violation(violations, para, index)
        unless @require_standard_styles && !has_style?(para) && has_formatting?(para)
          return
        end

        violations << create_violation(
          severity: :warning,
          message: "Paragraph #{index + 1} uses direct formatting instead of a style. " \
                   "Consider applying a standard paragraph style.",
          location: "Paragraph #{index + 1}",
          element: para,
        )
      end

      def add_run_formatting_violations(violations, para, index)
        para.runs.each_with_index do |run, run_index|
          next unless direct_run_formatting?(run)

          violations << run_formatting_violation(run, index, run_index)
        end
      end

      def direct_run_formatting?(run)
        run.is_a?(Uniword::Wordprocessingml::Run) && run.properties &&
          has_direct_run_formatting?(run)
      end

      def run_formatting_violation(run, index, run_index)
        create_violation(
          severity: :info,
          message: "Direct text formatting detected in paragraph #{index + 1}, run #{run_index + 1}. " \
                   "Consider using character styles for consistency.",
          location: "Paragraph #{index + 1}, Run #{run_index + 1}",
          element: run,
        )
      end

      private

      # Check if paragraph has a style applied
      #
      # @param paragraph [Paragraph] The paragraph to check
      # @return [Boolean] true if has style
      def has_style?(paragraph)
        style = paragraph.style
        style&.value && !style.value.empty?
      end

      # Check if paragraph has formatting properties
      #
      # @param paragraph [Paragraph] The paragraph to check
      # @return [Boolean] true if has formatting
      def has_formatting?(paragraph)
        props = paragraph.properties
        return false unless props

        PARAGRAPH_FORMATTING_PROPERTIES.any? { |name| props.method(name).call }
      end

      # Check if run has direct formatting
      #
      # @param run [Run] The run to check
      # @return [Boolean] true if has direct formatting
      def has_direct_run_formatting?(run)
        props = run.properties
        return false unless props

        RUN_FORMATTING_PROPERTIES.any? { |name| props.method(name).call }
      end
    end
  end
end
