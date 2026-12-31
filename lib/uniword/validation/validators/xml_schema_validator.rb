# frozen_string_literal: true

require "zip"
require "moxml"
# LayerValidator autoloaded via lib/uniword/validation.rb

module Uniword
  module Validation
    module Validators
      # Validates XML schema — well-formedness and XSD schema validity.
      #
      # This is Layer 4 validation. Two modes:
      # - Well-formedness: all XML parts parse without errors
      # - XSD validation: parts validated against OOXML XSD schemas
      #
      # XSD validation uses SchemaRegistry for namespace-aware schema selection.
      # Uses Moxml throughout: parse, namespace detection, and the
      # Moxml::XSD (Leptris engine) validator.
      #
      # @example Validate with XSD
      #   validator = XmlSchemaValidator.new("xml_schema" => { "xsd_validation" => true })
      #   result = validator.validate('/path/to/document.docx')
      class XmlSchemaValidator < LayerValidator
        # Markup Compatibility namespace — the mc:Ignorable attribute
        # itself lives here and is stripped during MCE preprocessing.
        MCE_NAMESPACE_URI =
          "http://schemas.openxmlformats.org/markup-compatibility/2006"

        def layer_name
          "XSD Schema"
        end

        def validate(path)
          issues = []
          Zip::File.open(path) { |zip| validate_zip(zip, issues) }
          build_result(issues)
        rescue Zip::Error => e
          issues << zip_error_issue(e)
          build_result(issues)
        end

        def validate_zip(zip, issues)
          xml_entries = zip.entries.select { |e| e.name.end_with?(".xml") }
          if xml_entries.empty?
            issues << no_xml_issue
            return
          end

          xml_entries.each { |entry| validate_entry(entry, issues) }
          validate_schemas(zip, xml_entries, issues) if xsd_validation?
        end

        def no_xml_issue
          Report::ValidationIssue.new(
            severity: "error",
            code: "XSD-001",
            message: "No XML files found in document",
            suggestion: "A valid DOCX must contain at least [Content_Types].xml.",
          )
        end

        def zip_error_issue(error)
          Report::ValidationIssue.new(
            severity: "error",
            code: "XSD-001",
            message: "Cannot open ZIP file: #{error.message}",
          )
        end

        private

        def validate_entry(entry, issues)
          content = entry.get_input_stream(&:read)
          moxml.parse(content, strict: true)
        rescue Moxml::ParseError => e
          issues << Report::ValidationIssue.new(
            severity: "error",
            code: "XSD-001",
            message: "Malformed XML in #{entry.name}: #{e.message}",
            part: entry.name,
            suggestion: "Fix the XML syntax error in this part.",
          )
        end

        def validate_schemas(_zip, xml_entries, issues)
          registry = SchemaRegistry.new

          xml_entries.each do |entry|
            validate_schema_entry(registry, entry, issues)
          end
        end

        def validate_schema_entry(registry, entry, issues)
          schema_path = registry.primary_schema_for_part(entry.name)
          return unless schema_path

          validate_entry_schema(registry, entry, schema_path, issues)
        end

        def validate_entry_schema(registry, entry, schema_path, issues)
          content = entry.get_input_stream(&:read)
          schema = registry.load_schema(schema_path)
          doc = moxml.parse(content)
          preprocess_mce(doc)
          append_schema_errors(schema, doc, entry, issues)
          check_unknown_namespaces(registry, content, entry.name, issues)
        rescue ArgumentError => e
          issues << schema_unavailable_issue(entry, e)
        rescue StandardError => e
          issues << cannot_validate_issue(entry, e)
        end

        def append_schema_errors(schema, doc, entry, issues)
          schema.validate(doc).each do |error|
            issues << Report::ValidationIssue.new(
              severity: "error",
              code: "XSD-002",
              message: error.to_s.gsub("\n", " ").strip,
              part: entry.name,
            )
          end
        end

        def schema_unavailable_issue(entry, error)
          Report::ValidationIssue.new(
            severity: "warning",
            code: "XSD-003",
            message: "Schema not available for #{entry.name}: #{error.message}",
            part: entry.name,
          )
        end

        def cannot_validate_issue(entry, error)
          Report::ValidationIssue.new(
            severity: "warning",
            code: "XSD-003",
            message: "Cannot validate #{entry.name}: #{error.message}",
            part: entry.name,
          )
        end

        # Apply MCE preprocessing per the part's own mc:Ignorable
        # declaration so strict XSD validation is not drowned in errors
        # for extension content:
        #
        # - mc:AlternateContent is unwrapped to the first understood
        #   mc:Choice (else the mc:Fallback) per MCE branch selection;
        # - elements in ignorable namespaces are removed (w15:docId,
        #   w16se:* settings extensions);
        # - attributes in ignorable namespaces are removed (w14:paraId,
        #   w14:textId), plus the mc:Ignorable attribute itself, which
        #   is undeclared on most roots in the transitional XSDs.
        #
        # Operates in place on the parsed document; never touches the
        # packaged bytes.
        #
        # @param doc [Moxml::Document] parsed part to clean
        # @return [void]
        def preprocess_mce(doc)
          root = doc.root
          return unless root

          uris = ignorable_namespace_uris(root)
          unwrap_alternate_content(doc, uris)
          remove_ignorable_elements(doc, uris) unless uris.empty?
          strip_mce_attributes(root, uris + [MCE_NAMESPACE_URI])
        end

        # Namespace URIs the root declares ignorable via mc:Ignorable.
        def ignorable_namespace_uris(root)
          ignorable = root["mc:Ignorable"]
          return [] if ignorable.nil? || ignorable.empty?

          prefix_uris = root.namespaces.to_h { |ns| [ns.prefix, ns.uri] }
          ignorable.split(/\s+/).filter_map { |prefix| prefix_uris[prefix] }
        end

        # Replace each mc:AlternateContent with the content of its first
        # understood mc:Choice, or its mc:Fallback when no Choice applies.
        def unwrap_alternate_content(doc, ignorable_uris)
          doc.xpath("//mc:AlternateContent", "mc" => MCE_NAMESPACE_URI)
            .to_a.reverse.each do |alternate|
            branch = chosen_branch(alternate, ignorable_uris)
            splice_branch(alternate, branch) if branch
            alternate.remove
          end
        end

        def splice_branch(alternate, branch)
          anchor = alternate
          branch.children.each do |child|
            anchor.add_next_sibling(child)
            anchor = child
          end
        end

        # The first mc:Choice whose required namespaces are all
        # non-ignorable, else the mc:Fallback, else nil.
        def chosen_branch(alternate, ignorable_uris)
          choices = alternate.xpath("./mc:Choice", "mc" => MCE_NAMESPACE_URI)
          choices.find do |choice|
            requires = choice.attributes
              .find { |attr| attr.name == "Requires" }
              &.value.to_s.split(/\s+/)
            requires.all? { |prefix| !ignorable_uris.include?(prefix) }
          end || alternate.at_xpath("./mc:Fallback", "mc" => MCE_NAMESPACE_URI)
        end

        # Remove elements whose namespace is declared ignorable.
        def remove_ignorable_elements(doc, uris)
          doc.traverse do |node|
            next unless node.is_a?(Moxml::Element)

            node.remove if uris.include?(node.namespace&.uri)
          end
        end

        # Remove attributes in ignorable namespaces from every element.
        def strip_mce_attributes(doc, uris)
          doc.traverse do |node|
            next unless node.is_a?(Moxml::Element)

            node.attributes.each do |attr|
              attr.remove if uris.include?(attr.namespace&.uri)
            end
          end
        end

        def check_unknown_namespaces(registry, content, part_name, issues)
          ns_uris = registry.detect_namespaces(content)
          unknown = registry.unknown_namespaces(ns_uris)

          unknown.each { |uri| issues << unknown_namespace_issue(uri, part_name) }
        end

        def unknown_namespace_issue(uri, part_name)
          Report::ValidationIssue.new(
            severity: "info",
            code: "XSD-003",
            message: "Unknown namespace: #{uri}",
            part: part_name,
            suggestion: "This namespace has no bundled XSD schema. " \
                        "Validation of its elements is skipped.",
          )
        end

        def build_result(issues)
          result = LayerValidationResult.new(layer_name)
          issues.each do |issue|
            case issue.severity
            when "error" then result.add_error("[#{issue.code}] #{issue.message}")
            when "warning" then result.add_warning("[#{issue.code}] #{issue.message}")
            else result.add_info("[#{issue.code}] #{issue.message}")
            end
          end
          result
        end

        def xsd_validation?
          layer_config["xsd_validation"] == true
        end

        def moxml
          @moxml ||= Moxml.new
        end

        def layer_config
          @config["xml_schema"] || {}
        end
      end
    end
  end
end
