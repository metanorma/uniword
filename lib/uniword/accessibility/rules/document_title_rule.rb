# frozen_string_literal: true

module Uniword
  module Accessibility
    module Rules
      # Document Title Rule - WCAG 2.4.2 Page Titled
      #
      # Responsibility: Check that document has a descriptive title
      # Single Responsibility: Document title validation only
      #
      # WCAG 2.4.2 Level A: Pages must have titles that describe topic or purpose
      class DocumentTitleRule < AccessibilityRule
        # Check document title
        #
        # @param document [Document] Document to check
        # @return [Array<AccessibilityViolation>] Found violations
        def check(document)
          title = extract_title(document)
          return [missing_title_violation(document)] if missing_title?(title)

          violations = []
          if short_title?(title)
            violations << short_title_violation(document, title)
          end
          violations
        end

        private

        def missing_title?(title)
          @config[:require_title] && (title.nil? || title.strip.empty?)
        end

        def short_title?(title)
          title && @config[:min_title_length] && title.length < @config[:min_title_length]
        end

        def missing_title_violation(document)
          create_violation(
            message: "Document missing title",
            element: document,
            severity: @config[:severity] || :error,
            suggestion: @config[:suggestion] ||
              "Document must have a descriptive title",
          )
        end

        def short_title_violation(document, title)
          create_violation(
            message: "Document title too short (#{title.length} chars)",
            element: document,
            severity: :warning,
            suggestion: "Title should be descriptive (min #{@config[:min_title_length]} chars)",
          )
        end

        # Extract title from document
        #
        # @param document [Document] Document to extract from
        # @return [String, nil] Document title
        def extract_title(document)
          # Try to get title from document metadata/properties
          if document.is_a?(Lutaml::Model::Serializable) && document.class.attributes.key?(:title)
            document.title
          elsif document.is_a?(Lutaml::Model::Serializable) && document.class.attributes.key?(:metadata)
            document.metadata&.title
          end
        end
      end
    end
  end
end
