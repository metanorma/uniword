# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Validates that mc:Ignorable namespace prefixes have xmlns declarations.
      #
      # DOC-100: mc:Ignorable lists prefixes that must have xmlns in scope
      # Validity rule: R1
      class McIgnorableNamespaceRule < Base
        MC_NS = "http://schemas.openxmlformats.org/markup-compatibility/2006"

        def code = "DOC-100"
        def validity_rule = "R1"

        def description
          "mc:Ignorable prefixes must have xmlns declarations in scope"
        end

        def category = :namespaces
        def severity = "error"

        PARTS = [
          "word/document.xml",
          "word/styles.xml",
          "word/settings.xml",
          "word/numbering.xml",
          "word/fontTable.xml",
          "word/webSettings.xml",
        ].freeze

        def applicable?(context)
          PARTS.any? { |p| context.part_exists?(p) }
        end

        def check(context)
          issues = []
          PARTS.each do |part_name|
            check_part(context, part_name, issues) if context.part_exists?(part_name)
          end
          issues
        end

        def check_part(context, part_name, issues)
          doc = context.part(part_name)
          root = doc&.root
          return unless root

          attr = ignorable_attribute(root)
          return unless attr

          prefixes = attr.value.strip.split(/\s+/)
          check_prefixes(root, prefixes, part_name, issues)
        end

        def ignorable_attribute(root)
          attr = root.attribute("Ignorable") ||
            root.attributes.find { |a| a.name == "Ignorable" }
          return nil unless attr

          value = attr.value.strip
          attr unless value.empty?
        end

        private

        def check_prefixes(root, prefixes, part_name, issues)
          declared = extract_declared_prefixes(root)
          prefixes.each do |prefix|
            next if declared.include?(prefix)

            issues << undeclared_prefix_issue(prefix, part_name)
          end
        end

        def undeclared_prefix_issue(prefix, part_name)
          issue(
            "mc:Ignorable prefix '#{prefix}' has no xmlns declaration " \
            "in scope in #{part_name}",
            part: part_name,
            suggestion: "Add xmlns:#{prefix} to the root element, " \
                        "or remove '#{prefix}' from mc:Ignorable.",
          )
        end

        def extract_declared_prefixes(root)
          root.namespaces.each_with_object(Set.new) do |ns, set|
            set << ns.prefix if ns.prefix
          end
        end
      end
    end
  end
end
