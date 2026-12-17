# frozen_string_literal: true

module Uniword
  module Accessibility
    module Rules
      # Image Alt Text Rule - WCAG 1.1.1 Non-text Content
      #
      # Responsibility: Check that images have alternative text
      # Single Responsibility: Image alt text validation only
      #
      # WCAG 1.1.1 Level A: All non-text content must have text alternative
      class ImageAltTextRule < AccessibilityRule
        # Check document images for alt text
        #
        # @param document [Document] Document to check
        # @return [Array<AccessibilityViolation>] Found violations
        UNHELPFUL_ALT_TEXTS = %w[image picture photo img graphic icon].freeze

        def check(document)
          violations = []
          document.images.each_with_index do |image, index|
            violations.concat(image_violations(image, index))
          end
          violations
        end

        def image_violations(image, index)
          alt_text = image.alt_text
          return [missing_alt_text_violation(image, index)] if alt_text.nil?
          return [] unless @config[:check_quality]

          check_alt_text_quality(image, alt_text, index)
        end

        def missing_alt_text_violation(image, index)
          create_violation(
            message: "Image #{index + 1} missing alternative text",
            element: image,
            severity: @config[:severity] || :error,
            suggestion: missing_alt_text_suggestion(image),
          )
        end

        private

        # Word's older Alt Text dialog had both a Title and a Description
        # field, and templates from that era put the description in Title.
        # Title is a caption, not a text alternative, so the image still
        # counts as undescribed — but say where the text already is.
        #
        # @param drawing [Wordprocessingml::Drawing] Drawing being reported
        # @return [String] Suggestion text
        def missing_alt_text_suggestion(drawing)
          title = drawing.alt_title
          if title
            return "Move the drawing's docPr title (#{title.inspect}) into " \
                   "its descr attribute; title is a caption, not alt text"
          end

          @config[:suggestion] ||
            "Add descriptive alternative text via the drawing's " \
            "docPr descr attribute"
        end

        # Check quality of alt text
        #
        # @param image [Wordprocessingml::Drawing] Drawing to check
        # @param alt_text [String] Alternative text read from the drawing
        # @param index [Integer] Image index
        # @return [Array<AccessibilityViolation>] Quality violations
        def check_alt_text_quality(image, alt_text, index)
          violations = []
          violations << short_alt_text_violation(image, alt_text, index) if too_short?(alt_text)
          violations << long_alt_text_violation(image, alt_text, index) if too_long?(alt_text)
          violations << generic_alt_text_violation(image, alt_text, index) if unhelpful_alt_text?(alt_text)
          violations
        end

        def too_short?(alt_text)
          @config[:min_length] && alt_text.length < @config[:min_length]
        end

        def too_long?(alt_text)
          @config[:max_length] && alt_text.length > @config[:max_length]
        end

        def unhelpful_alt_text?(alt_text)
          alt_lower = alt_text.downcase
          UNHELPFUL_ALT_TEXTS.any? do |word|
            alt_lower == word || alt_lower.start_with?("#{word} of")
          end
        end

        def short_alt_text_violation(image, alt_text, index)
          create_violation(
            message: "Image #{index + 1} has insufficient alt text " \
                     "(too short: #{alt_text.length} chars)",
            element: image,
            severity: :warning,
            suggestion: "Alternative text should describe the image " \
                        "content meaningfully " \
                        "(min #{@config[:min_length]} chars)",
          )
        end

        def long_alt_text_violation(image, alt_text, index)
          create_violation(
            message: "Image #{index + 1} has excessive alt text " \
                     "(too long: #{alt_text.length} chars)",
            element: image,
            severity: :warning,
            suggestion: "Keep alternative text concise " \
                        "(max #{@config[:max_length]} chars)",
          )
        end

        def generic_alt_text_violation(image, alt_text, index)
          create_violation(
            message: "Image #{index + 1} has generic alt text: '#{alt_text}'",
            element: image,
            severity: :warning,
            suggestion: "Describe what the image shows, not that it's an image",
          )
        end
      end
    end
  end
end
