# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates bookmark consistency.
      #
      # DOC-040: bookmarkStart/bookmarkEnd IDs are paired
      # DOC-041: bookmarkStart name uniqueness
      # DOC-042: hyperlink bookmark targets exist
      class BookmarksRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

        def code = "DOC-040"
        def category = :bookmarks
        def severity = "error"

        def applicable?(context)
          context.part_exists?("word/document.xml")
        end

        def check(context)
          issues = []
          doc = context.document_xml
          return issues unless doc

          names = doc.root.xpath(".//w:bookmarkStart/@w:name", "w" => W_NS).map(&:value)
          check_paired_bookmarks(doc, issues)
          check_bookmark_name_uniqueness(names, issues)
          check_hyperlink_targets(doc, names, issues)
          issues
        end

        # DOC-040: Paired bookmarks
        def check_paired_bookmarks(doc, issues)
          start_ids = bookmark_ids(doc, "bookmarkStart")
          end_ids = bookmark_ids(doc, "bookmarkEnd").to_set
          start_ids.each do |id|
            next if end_ids.include?(id)

            issues << unpaired_bookmark_issue(id)
          end
        end

        def bookmark_ids(doc, element)
          doc.root.xpath(".//w:#{element}/@w:id", "w" => W_NS).map(&:value)
        end

        def unpaired_bookmark_issue(id)
          issue(
            "bookmarkStart id='#{id}' has no matching bookmarkEnd",
            part: "word/document.xml",
            suggestion: "Add a <w:bookmarkEnd w:id='#{id}'/> to close " \
                        "this bookmark.",
          )
        end

        # DOC-041: Name uniqueness
        def check_bookmark_name_uniqueness(names, issues)
          seen = {}
          names.each do |name|
            if seen[name]
              issues << duplicate_bookmark_issue(name)
            else
              seen[name] = true
            end
          end
        end

        def duplicate_bookmark_issue(name)
          issue(
            "Duplicate bookmark name '#{name}'",
            code: "DOC-041",
            severity: "warning",
            part: "word/document.xml",
            suggestion: "Bookmark names should be unique within a document.",
          )
        end

        # DOC-042: Hyperlink anchor targets
        def check_hyperlink_targets(doc, names, issues)
          anchors = Set.new(names)
          doc.root.xpath(".//w:hyperlink/@w:anchor", "w" => W_NS).each do |anchor|
            next if anchors.include?(anchor.value)

            issues << missing_anchor_issue(anchor.value)
          end
        end

        def missing_anchor_issue(value)
          issue(
            "Hyperlink target bookmark '#{value}' does not exist",
            code: "DOC-042",
            part: "word/document.xml",
            suggestion: "Create a bookmark named '#{value}' or " \
                        "fix the hyperlink anchor.",
          )
        end
      end
    end
  end
end
