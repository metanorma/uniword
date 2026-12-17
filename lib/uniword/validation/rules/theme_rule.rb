# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates theme references.
      #
      # DOC-080: Theme relationship exists if theme colors/fonts referenced
      # DOC-081: Theme part is well-formed DrawingML
      class ThemeRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        A_NS = "http://schemas.openxmlformats.org/drawingml/2006/main"

        def code = "DOC-080"
        def category = :theme
        def severity = "warning"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          issues = []
          doc = context.document_xml
          return issues unless doc

          report_missing_theme_relationship(context, issues) if uses_theme?(doc)
          check_theme_well_formed(context, issues) if theme_part_present?(context)
          issues
        end

        def uses_theme?(doc)
          doc.root.xpath(".//@w:val", "w" => W_NS).any? do |attr|
            attr.value&.start_with?("theme")
          end
        end

        def has_theme_relationship?(context)
          context.relationships.any? { |rel| rel[:type]&.include?("theme") }
        end

        def theme_part_present?(context)
          context.part_exists?("word/theme/theme1.xml")
        end

        # DOC-080: Theme referenced but not available
        def report_missing_theme_relationship(context, issues)
          return if has_theme_relationship?(context) || theme_part_present?(context)

          issues << issue(
            "Document uses theme colors/fonts but no theme relationship exists",
            part: "word/document.xml",
            suggestion: "Add a theme relationship in document.xml.rels " \
                        "pointing to word/theme/theme1.xml.",
          )
        end

        private

        def check_theme_well_formed(context, issues)
          raw = context.part_raw("word/theme/theme1.xml")
          return unless raw

          root = Moxml.parse(raw).root
          return if root&.name == "theme"

          issues << invalid_root_issue
        rescue Moxml::ParseError => e
          issues << malformed_theme_issue(e)
        end

        def invalid_root_issue
          issue(
            "Theme part root element is not <a:theme>",
            code: "DOC-081",
            severity: "error",
            part: "word/theme/theme1.xml",
            suggestion: "The theme part should have <a:theme> as its " \
                        "root element per DrawingML specification.",
          )
        end

        def malformed_theme_issue(error)
          issue(
            "Theme part is malformed: #{error.message}",
            code: "DOC-081",
            severity: "error",
            part: "word/theme/theme1.xml",
            suggestion: "Fix the XML syntax in the theme part.",
          )
        end
      end
    end
  end
end
