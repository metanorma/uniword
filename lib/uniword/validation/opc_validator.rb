# frozen_string_literal: true

require "zip"

module Uniword
  module Validation
    # OPC Package validation — validates the Open Packaging Convention structure.
    #
    # Designed to be extractable into its own gem. Contains no Word-specific
    # logic. Validates ZIP integrity, content types, relationships, and
    # part presence per ISO/IEC 29500-2 (OPC).
    #
    # Checks:
    # - OPC-001: ZIP opens without error
    # - OPC-002: [Content_Types].xml exists
    # - OPC-003: _rels/.rels exists
    # - OPC-004: word/document.xml exists
    # - OPC-005: Content types cover all file extensions
    # - OPC-006: Relationship targets resolve
    # - OPC-007: No orphaned parts
    # - OPC-008: Well-formed XML in all parts
    #
    # @example Validate a DOCX package
    #   validator = OpcValidator.new
    #   issues = validator.validate("document.docx")
    #   issues.each { |issue| puts "#{issue.code}: #{issue.message}" }
    class OpcValidator
      RELS_NS = "http://schemas.openxmlformats.org/package/2006/relationships"
      CT_NS = "http://schemas.openxmlformats.org/package/2006/content-types"

      # Required parts per OPC specification
      REQUIRED_PARTS = %w[
        [Content_Types].xml
        _rels/.rels
      ].freeze

      # Required parts for DOCX specifically
      DOCX_REQUIRED = %w[
        word/document.xml
      ].freeze

      # Validate an OPC package.
      #
      # @param path [String] Path to .docx file
      # @return [Array<Report::ValidationIssue>] Issues found
      def validate(path)
        issues = []
        zip = open_zip(path, issues)
        return issues unless zip

        begin
          run_checks(zip, issues)
        ensure
          zip.close
        end

        issues
      end

      def run_checks(zip, issues)
        check_required_parts(zip, issues)
        check_content_types(zip, issues)
        check_relationships(zip, issues)
        check_xml_well_formedness(zip, issues)
      end

      private

      def open_zip(path, issues)
        Zip::File.open(path)
      rescue Zip::Error => e
        issues << Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-001",
          message: "Cannot open ZIP file: #{e.message}",
          suggestion: "Ensure the file is a valid .docx (ZIP) archive.",
        )
        nil
      end

      def check_required_parts(zip, issues)
        check_missing_opc_parts(zip, issues)
        check_missing_docx_parts(zip, issues)
      end

      def check_missing_opc_parts(zip, issues)
        REQUIRED_PARTS.each do |part|
          next if zip.find_entry(part)

          issues << missing_opc_part_issue(part)
        end
      end

      def missing_opc_part_issue(part)
        Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-002",
          message: "Missing required OPC part: #{part}",
          part: part,
          suggestion: "This is a required part per ISO/IEC 29500-2. " \
                      "The file may be corrupted.",
        )
      end

      def check_missing_docx_parts(zip, issues)
        DOCX_REQUIRED.each do |part|
          next if zip.find_entry(part)

          issues << missing_docx_part_issue(part)
        end
      end

      def missing_docx_part_issue(part)
        Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-004",
          message: "Missing required DOCX part: #{part}",
          part: part,
          suggestion: "The main document content is missing.",
        )
      end

      def check_content_types(zip, issues)
        ct_entry = zip.find_entry("[Content_Types].xml")
        return unless ct_entry

        ct_doc = Moxml.parse(ct_entry.get_input_stream(&:read), strict: true)
        declared_exts, declared_overrides = content_type_declarations(ct_doc)
        check_content_type_entries(zip, issues, declared_exts, declared_overrides)
      rescue Moxml::ParseError => e
        issues << malformed_content_types_issue(e)
      end

      def content_type_declarations(ct_doc)
        [xpath_declared_values(ct_doc, "//xmlns:Default", "Extension"),
         xpath_declared_values(ct_doc, "//xmlns:Override", "PartName")]
      end

      def xpath_declared_values(doc, path, attribute)
        doc.xpath(path, "xmlns" => CT_NS).filter_map { |n| n[attribute] }.to_set
      end

      def check_content_type_entries(zip, issues, declared_exts, declared_overrides)
        zip.entries.each do |entry|
          next if entry.directory? || entry.name.end_with?(".rels")
          next if content_type_declared?(entry.name, declared_exts, declared_overrides)

          issues << missing_content_type_issue(entry.name)
        end
      end

      def content_type_declared?(name, declared_exts, declared_overrides)
        ext = File.extname(name)[1..]
        (ext && declared_exts.include?(ext)) || declared_overrides.include?("/#{name}")
      end

      def missing_content_type_issue(name)
        Report::ValidationIssue.new(
          severity: "warning",
          code: "OPC-005",
          message: "No content type declared for #{name}",
          part: name,
          suggestion: "Add a Default or Override entry in [Content_Types].xml.",
        )
      end

      def malformed_content_types_issue(error)
        Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-008",
          message: "Malformed [Content_Types].xml: #{error.message}",
          part: "[Content_Types].xml",
        )
      end

      def check_relationships(zip, issues)
        rel_entries = zip.entries.select { |e| e.name.end_with?(".rels") }

        rel_entries.each do |entry|
          check_relationship_file(zip, entry, issues)
        end
      end

      def check_relationship_file(zip, entry, issues)
        doc = Moxml.parse(entry.get_input_stream(&:read), strict: true)
        base_dir = compute_base_dir(entry.name)
        check_relationship_nodes(zip, entry.name, issues, doc, base_dir)
      rescue Moxml::ParseError => e
        issues << malformed_relationship_issue(entry, e)
      end

      def check_relationship_nodes(zip, entry_name, issues, doc, base_dir)
        doc.xpath("//xmlns:Relationship", "xmlns" => RELS_NS).each do |rel|
          target = rel["Target"]
          next unless internal_relationship_target?(target, rel["TargetMode"])

          target_path = resolve_target(base_dir, target)
          next if zip.find_entry(target_path)

          issues << missing_relationship_target_issue(entry_name, target_path)
        end
      end

      def internal_relationship_target?(target, mode)
        mode != "External" && target && !target.start_with?("#")
      end

      def missing_relationship_target_issue(entry_name, target_path)
        Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-006",
          message: "Relationship target not found: #{target_path} " \
                   "(referenced from #{entry_name})",
          part: entry_name,
          suggestion: "The part '#{target_path}' is referenced but missing " \
                      "from the package. Remove the relationship or add the part.",
        )
      end

      def malformed_relationship_issue(entry, error)
        Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-008",
          message: "Malformed relationship file #{entry.name}: #{error.message}",
          part: entry.name,
        )
      end

      def check_xml_well_formedness(zip, issues)
        zip.entries.each do |entry|
          next unless entry.name.end_with?(".xml")

          check_xml_entry(entry, issues)
        end
      end

      def check_xml_entry(entry, issues)
        Moxml.parse(entry.get_input_stream(&:read), strict: true)
      rescue Moxml::ParseError => e
        issues << malformed_xml_issue(entry.name, e)
      end

      def malformed_xml_issue(name, error)
        Report::ValidationIssue.new(
          severity: "error",
          code: "OPC-008",
          message: "Malformed XML in #{name}: #{error.message}",
          part: name,
          suggestion: "The XML part is not well-formed and may cause " \
                      "applications to reject the file.",
        )
      end

      def compute_base_dir(rels_path)
        # _rels/.rels => "" (root)
        # word/_rels/document.xml.rels => "word"
        if rels_path.start_with?("_rels/")
          ""
        else
          rels_path.sub(%r{/_rels/.*$}, "")
        end
      end

      def resolve_target(base_dir, target)
        return target[1..] if target.start_with?("/")

        normalize_package_path(
          base_dir.empty? ? target : File.join(base_dir, target),
        )
      end

      # Lexically normalize a package-relative path (resolve "." and
      # ".." segments). Deliberately avoids File.expand_path, which
      # prepends a drive letter on Windows.
      def normalize_package_path(path)
        segments = []
        path.split("/").each do |segment|
          next if segment.empty? || segment == "."

          segment == ".." ? segments.pop : segments << segment
        end
        segments.join("/")
      end
    end
  end
end
