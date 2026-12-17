# frozen_string_literal: true

module Uniword
  module Quality
    # Checks that images have accessibility text.
    #
    # Responsibility: Validate image accessibility.
    # Single Responsibility - only checks image alt text.
    #
    # Validates:
    # - Images have alt text
    # - Alt text meets minimum length requirements
    # - Document is accessible for screen readers
    #
    # @example Configuration
    #   image_alt_text:
    #     enabled: true
    #     require_alt_text: true
    #     min_length: 10
    class ImageAltTextRule < QualityRule
      def initialize(config = {})
        super
        @require_alt_text = @config.fetch(:require_alt_text, true)
        @min_length = @config[:min_length] || 10
      end

      # Check document for image alt text violations
      #
      # @param document [Document] The document to check
      # @return [Array<QualityViolation>] List of violations found
      def check(document)
        return [] unless @require_alt_text

        document.images.each_with_index.filter_map do |drawing, index|
          image_violation(drawing, index + 1)
        end
      end

      private

      def image_violation(drawing, image_count)
        alt_text = drawing.alt_text
        return missing_alt_text_violation(drawing, image_count) if alt_text.nil?
        return short_alt_text_violation(drawing, image_count, alt_text) if alt_text.length < @min_length

        nil
      end

      def missing_alt_text_violation(drawing, image_count)
        create_violation(
          severity: :error,
          message: "Image #{image_count} is missing alt text. " \
                   "Alt text is required for accessibility.",
          location: "Image #{image_count}",
          element: drawing,
        )
      end

      def short_alt_text_violation(drawing, image_count, alt_text)
        create_violation(
          severity: :warning,
          message: "Image #{image_count} has alt text that is too short " \
                   "(#{alt_text.length} characters, minimum: #{@min_length}). " \
                   "Provide more descriptive alt text.",
          location: "Image #{image_count}",
          element: drawing,
        )
      end
    end
  end
end
