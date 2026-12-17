# frozen_string_literal: true

module Uniword
  module Accessibility
    module Rules
      # Language Specification Rule - WCAG 3.1.1 Language of Page
      #
      # Responsibility: Check that document language is specified
      # Single Responsibility: Language specification validation only
      #
      # WCAG 3.1.1 Level A: Default human language of page can be programmatically determined
      class LanguageSpecificationRule < AccessibilityRule
        # Check document language specification
        #
        # @param document [Document] Document to check
        # @return [Array<AccessibilityViolation>] Found violations
        def check(document)
          return [] unless @config[:require_language]

          language = extract_language(document)
          return [] unless language.nil? || language.strip.empty?

          [missing_language_violation(document)]
        end

        private

        def missing_language_violation(document)
          create_violation(
            message: "Document language not specified",
            element: document,
            severity: @config[:severity] || :error,
            suggestion: @config[:suggestion] ||
              "Set document language property for screen readers",
          )
        end

        # Extract language from document
        #
        # @param document [Document] Document to extract from
        # @return [String, nil] Document language code
        def extract_language(document)
          # Try to get language from document metadata/properties
          if document.is_a?(Lutaml::Model::Serializable) && document.class.attributes.key?(:language)
            document.language
          elsif document.is_a?(Lutaml::Model::Serializable) && document.class.attributes.key?(:metadata)
            document.metadata&.language
          end
        end
      end
    end
  end
end
