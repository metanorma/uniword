# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates numbering elements are properly structured.
      #
      # DOC-103: Level elements and lvlOverride are consistent
      # Validity rules: R4, R5
      class NumberingPreservationRule < Base
        W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

        LEVEL_CHILDREN = %w[start numFmt suff lvlRestart lvlText lvlJc pPr ind
                            rPr].freeze

        def code = "DOC-103"
        def validity_rule = "R4"

        def description
          "Numbering level elements and lvlOverride/startOverride are properly structured"
        end

        def category = :numbering
        def severity = "warning"

        def applicable?(context)
          context.part_exists?("word/numbering.xml")
        end

        def check(context)
          issues = []
          doc = context.numbering_xml
          return issues unless doc

          check_abstract_num_integrity(doc, issues)
          check_num_instance_integrity(doc, issues)
          check_ilvl_range(doc, issues)
          check_lvl_overrides(doc, issues)

          issues
        end

        private

        def check_abstract_num_integrity(doc, issues)
          doc.root.xpath(".//w:abstractNum", "w" => W_NS).each do |abs|
            levels = abs.xpath("w:lvl", "w" => W_NS)
            next unless levels.empty?

            issues << abstract_num_issue(abs["w:abstractNumId"])
          end
        end

        def abstract_num_issue(abs_id)
          issue(
            "Abstract numbering #{abs_id} has no levels defined",
            part: "word/numbering.xml",
            severity: "warning",
            code: "DOC-103",
          )
        end

        def check_num_instance_integrity(doc, issues)
          doc.root.xpath(".//w:num", "w" => W_NS).each do |num|
            check_num_instance(doc, num, issues)
          end
        end

        def check_num_instance(doc, num, issues)
          num_id = num["w:numId"]
          abs_ref = num.at_xpath("w:abstractNumId/@w:val", "w" => W_NS)
          unless abs_ref
            issues << missing_abstract_ref_issue(num_id)
            return
          end

          abs_id = abs_ref.value
          return if find_abstract_num(doc, abs_id)

          issues << missing_abstract_num_issue(num_id, abs_id)
        end

        def find_abstract_num(doc, abs_id)
          doc.root.at_xpath(".//w:abstractNum[@w:abstractNumId='#{abs_id}']",
                            "w" => W_NS)
        end

        def missing_abstract_ref_issue(num_id)
          issue(
            "Numbering instance numId=#{num_id} missing abstractNumId reference",
            part: "word/numbering.xml",
            code: "DOC-103",
          )
        end

        def missing_abstract_num_issue(num_id, abs_id)
          issue(
            "Numbering instance numId=#{num_id} references " \
            "non-existent abstractNumId #{abs_id}",
            part: "word/numbering.xml",
            code: "DOC-103",
          )
        end

        def check_ilvl_range(doc, issues)
          doc.root.xpath(".//w:lvl/@w:ilvl", "w" => W_NS).each do |attr|
            ilvl = attr.value.to_i
            next if ilvl.between?(0, 8)

            issues << issue(
              "Level ilvl=#{ilvl} is out of valid range (0-8)",
              part: "word/numbering.xml",
              severity: "warning",
              code: "DOC-103",
            )
          end
        end

        # R5: Check lvlOverride/startOverride inside num instances
        def check_lvl_overrides(doc, issues)
          doc.root.xpath(".//w:num", "w" => W_NS).each do |num|
            check_num_overrides(num, issues)
          end
        end

        def check_num_overrides(num, issues)
          num_id = num["w:numId"]
          num.xpath("w:lvlOverride", "w" => W_NS).each do |override|
            check_lvl_override(num_id, override, issues)
          end
        end

        def check_lvl_override(num_id, override, issues)
          ilvl = override["w:ilvl"]
          issues << missing_ilvl_issue(num_id) unless ilvl
          check_start_override(num_id, ilvl, override, issues)
        end

        def check_start_override(num_id, ilvl, override, issues)
          start_ov = override.at_xpath("w:startOverride", "w" => W_NS)
          return unless start_ov

          start_val = start_ov["w:val"]
          return unless start_val && start_val.to_i < 1

          issues << invalid_start_override_issue(num_id, ilvl, start_val)
        end

        def missing_ilvl_issue(num_id)
          issue(
            "lvlOverride in numId=#{num_id} missing w:ilvl attribute",
            part: "word/numbering.xml",
            code: "DOC-103",
          )
        end

        def invalid_start_override_issue(num_id, ilvl, start_val)
          issue(
            "startOverride in numId=#{num_id} lvlOverride ilvl=#{ilvl} " \
            "has invalid val=#{start_val} (must be >= 1)",
            part: "word/numbering.xml",
            severity: "warning",
            code: "DOC-103",
          )
        end
      end
    end
  end
end
