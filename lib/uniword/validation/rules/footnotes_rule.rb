# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates footnotes and endnotes consistency.
      #
      # DOC-020: footnotePr/endnotePr implies footnotes.xml/endnotes.xml exists
      # DOC-021: footnoteReference/endnoteReference IDs exist in parts
      # DOC-022: Separator entries present when footnotePr defined
      class FootnotesRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

        def code = "DOC-020"
        def category = :footnotes
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/settings.xml")
        end

        def check(context)
          settings = context.settings_xml
          return [] unless settings

          footnote_pr = property_declared?(settings, "footnotePr")
          endnote_pr = property_declared?(settings, "endnotePr")

          issues = part_issues(context, footnote_pr, endnote_pr)
          check_separators(context, footnote_pr, endnote_pr, issues)
          check_footnote_references(context, issues)
          issues
        end

        private

        def property_declared?(settings, element)
          settings.root.xpath(".//w:#{element}", "w" => W_NS).any?
        end

        def part_issues(context, footnote_pr, endnote_pr)
          issues = []
          add_missing_part_issue(issues, context, footnote_pr, "footnote")
          add_missing_part_issue(issues, context, endnote_pr, "endnote")
          issues
        end

        def add_missing_part_issue(issues, context, declared, kind)
          return unless declared && !context.part_exists?("word/#{kind}s.xml")

          issues << issue(
            "settings.xml declares #{kind}Pr but word/#{kind}s.xml is missing",
            part: "word/settings.xml",
            suggestion: "Add a minimal #{kind}s.xml with separator entries " \
                        "(id=-1, id=0), or remove #{kind}Pr from settings.xml " \
                        "if no #{kind}s are used.",
          )
        end

        def check_separators(context, footnote_pr, endnote_pr, issues)
          check_separator(context, issues, "footnote") if footnote_pr
          check_separator(context, issues, "endnote") if endnote_pr
        end

        def check_separator(context, issues, kind)
          part = "word/#{kind}s.xml"
          return unless context.part_exists?(part)

          doc = context.part(part)
          return unless doc

          ids = doc.root.xpath(".//w:#{kind}/@w:id", "w" => W_NS).to_set(&:value)
          return if ids.include?("-1")

          add_separator_issue(issues, kind)
        end

        def add_separator_issue(issues, kind)
          issues << issue("#{kind.capitalize}s missing separator entry (id=-1)",
                          code: "DOC-022", severity: "warning",
                          part: "word/#{kind}s.xml",
                          suggestion: "Add a separator #{kind} with id=-1.")
        end

        def check_footnote_references(context, issues)
          doc = context.document_xml
          return unless doc

          { "footnote" => "footnotes.xml", "endnote" => "endnotes.xml" }.each do |kind, file|
            report_missing_refs(issues, ref_ids(doc, "#{kind}Reference"),
                                defined_ids(context, "word/#{file}", kind), kind, file)
          end
        end

        def ref_ids(doc, tag)
          doc.root.xpath(".//w:#{tag}/@w:id", "w" => W_NS).to_set(&:value).reject { |id| id.to_i.negative? }
        end

        def defined_ids(context, part, kind)
          return Set.new unless context.part_exists?(part)

          doc = context.part(part)
          return Set.new unless doc

          doc.root.xpath(".//w:#{kind}/@w:id", "w" => W_NS).to_set(&:value)
        end

        def report_missing_refs(issues, refs, defined, kind, file)
          (refs - defined.to_a).each do |id|
            issues << issue(
              "#{kind}Reference id='#{id}' not found in #{file}",
              code: "DOC-021",
              part: "word/document.xml",
              suggestion: "Add #{kind} entry with id='#{id}' to word/#{file}.",
            )
          end
        end
      end
    end
  end
end
