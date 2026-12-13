# frozen_string_literal: true

require "zip"
require "nokogiri"
require "canon"

module Uniword
  module Diff
    # Compares two DOCX files at the ZIP/XML/OPC structural level.
    #
    # Detects differences in:
    # - ZIP entries (added/removed parts)
    # - ZIP entry metadata (compression, text/binary flag, timestamps)
    # - XML content (semantic equivalence via Canon, element structure)
    # - OPC validation (content types, relationships, required parts)
    #
    # Unlike DocumentDiffer (which compares loaded DocumentRoot models),
    # PackageDiffer works on raw DOCX ZIP contents, detecting what Word
    # or other applications changed during repair.
    #
    # @example Basic comparison
    #   differ = PackageDiffer.new("bad.docx", "repaired.docx")
    #   result = differ.diff
    #   puts result.summary
    #
    # @example With Canon semantic comparison
    #   result = PackageDiffer.new("bad.docx", "repaired.docx",
    #     canon: true).diff
    #   result.modified_parts.each do |p|
    #     puts "#{p.name}: canon_equivalent=#{p.canon_equivalent}"
    #   end
    class PackageDiffer
      # Required parts for a valid OOXML DOCX package.
      REQUIRED_PARTS = %w[
        [Content_Types].xml
        _rels/.rels
        word/document.xml
      ].freeze

      # Standard DOCX parts and their expected content types.
      STANDARD_CONTENT_TYPES = {
        "word/document.xml" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
        "word/styles.xml" => "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml",
        "word/settings.xml" => "application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml",
        "word/fontTable.xml" => "application/vnd.openxmlformats-officedocument.wordprocessingml.fontTable+xml",
        "word/webSettings.xml" => "application/vnd.openxmlformats-officedocument.wordprocessingml.webSettings+xml",
        "word/theme/theme1.xml" => "application/vnd.openxmlformats-officedocument.theme+xml",
        "docProps/core.xml" => "application/vnd.openxmlformats-package.core-properties+xml",
        "docProps/app.xml" => "application/vnd.openxmlformats-officedocument.extended-properties+xml",
      }.freeze

      # Initialize with two DOCX file paths.
      #
      # @param old_path [String] Path to original DOCX
      # @param new_path [String] Path to modified/repaired DOCX
      # @param canon [Boolean] Whether to use Canon for semantic XML comparison
      # @param canon_profile [Symbol] Canon match profile to use
      def initialize(old_path, new_path, canon: false,
                     canon_profile: :spec_friendly)
        @old_path = old_path
        @new_path = new_path
        @canon = canon
        @canon_profile = canon_profile
      end

      # Perform structural diff and return a PackageDiffResult.
      #
      # @return [PackageDiffResult]
      def diff
        old_zip = Zip::File.open(@old_path)
        new_zip = Zip::File.open(@new_path)

        begin
          build_diff_result(old_zip, new_zip)
        ensure
          old_zip.close
          new_zip.close
        end
      end

      private

      def build_diff_result(old_zip, new_zip)
        part_diff = diff_parts(old_zip, new_zip)
        PackageDiffResult.new(
          **part_summary_fields(part_diff),
          xml_changes: diff_xml_content(old_zip, new_zip, part_diff),
          zip_metadata_changes: diff_zip_metadata(old_zip, new_zip),
          opc_issues: validate_opc(old_zip, new_zip),
        )
      end

      def part_summary_fields(part_diff)
        {
          old_path: @old_path,
          new_path: @new_path,
          added_parts: part_diff[:added],
          removed_parts: part_diff[:removed],
          modified_parts: part_diff[:modified],
          unchanged_parts: part_diff[:unchanged],
        }
      end

      # Compare ZIP entry lists to find added/removed/modified parts.
      #
      # @return [Hash] Lists of added, removed, modified, unchanged parts
      def diff_parts(old_zip, new_zip)
        old_entries = file_entry_names(old_zip)
        new_entries = file_entry_names(new_zip)

        added = (new_entries - old_entries).sort
        removed = (old_entries - new_entries).sort
        modified, unchanged = classify_common_parts(old_zip, new_zip,
                                                    old_entries & new_entries)

        { added: added, removed: removed, modified: modified,
          unchanged: unchanged }
      end

      def file_entry_names(zip)
        zip.entries.reject(&:directory?).to_set(&:name)
      end

      # Byte-identical common parts are unchanged; the rest are modified.
      # Both lists come out in part-name order.
      def classify_common_parts(old_zip, new_zip, common)
        unchanged, changed = common.sort.partition do |name|
          old_zip.read(name) == new_zip.read(name)
        end
        modified = changed.map { |name| modified_part_change(old_zip, new_zip, name) }

        [modified, unchanged]
      end

      def modified_part_change(old_zip, new_zip, name)
        PartChange.new(
          name: name,
          old_size: old_zip.find_entry(name).size,
          new_size: new_zip.find_entry(name).size,
          changes: [],
        )
      end

      # Compare XML content for modified parts.
      # Uses Canon for semantic comparison when enabled.
      #
      # @return [Array<XmlChange>]
      def diff_xml_content(old_zip, new_zip, part_diff)
        changes = []

        part_diff[:modified].each do |part_change|
          changes.concat(diff_modified_xml_part(old_zip, new_zip, part_change))
        end

        changes
      end

      def diff_modified_xml_part(old_zip, new_zip, part_change)
        name = part_change.name
        return [] unless name.end_with?(".xml")

        old_xml = old_zip.read(name)
        new_xml = new_zip.read(name)

        check_canon_equivalence(part_change, old_xml, new_xml) if @canon

        # Structural comparison (always run)
        part_changes = compare_xml(name, old_xml, new_xml)
        part_change.changes = part_changes
        part_changes
      end

      # Check semantic equivalence using Canon.
      #
      # @param part_change [PartChange] the part to check
      # @param old_xml [String]
      # @param new_xml [String]
      def check_canon_equivalence(part_change, old_xml, new_xml)
        comparison = canon_comparison(old_xml, new_xml)
        part_change.canon_equivalent = comparison[:equivalent]
        part_change.canon_summary = comparison[:summary] if comparison[:summary]
      rescue StandardError => e
        part_change.canon_equivalent = false
        part_change.canon_summary = "Canon error: #{e.message}"
      end

      # The summary is only set for non-equivalent parts.
      def canon_comparison(old_xml, new_xml)
        result = Canon::Comparison.equivalent?(
          old_xml, new_xml,
          format: :xml,
          profile: @canon_profile,
          verbose: true
        )
        summary = result.equivalent? ? nil : canon_differences_summary(result.normative_differences)
        { equivalent: result.equivalent?, summary: summary }
      end

      def canon_differences_summary(diffs)
        return "No normative differences found" if diffs.empty?

        summary = diffs.first(3).map do |d|
          "#{d.dimension}: #{d.path} — #{d.reason}"
        end.join("; ")
        summary += " (#{diffs.size} differences total)" if diffs.size > 3
        summary
      end

      # Compare two XML strings and return structural changes.
      #
      # @param part_name [String] ZIP part name
      # @param old_xml [String] Original XML content
      # @param new_xml [String] Modified XML content
      # @return [Array<XmlChange>]
      def compare_xml(part_name, old_xml, new_xml)
        old_doc = Moxml.parse(old_xml)
        new_doc = Moxml.parse(new_xml)

        structural_changes(part_name, old_doc, new_doc)
      rescue Moxml::ParseError
        []
      end

      # Namespaces first, then root attributes, then element counts.
      def structural_changes(part_name, old_doc, new_doc)
        changes = diff_namespaces(part_name, old_doc, new_doc)
        changes.concat(diff_root_attributes(part_name, old_doc, new_doc))
        changes.concat(diff_element_counts(part_name, old_doc, new_doc))
        changes
      end

      # Compare ZIP entry metadata between two packages.
      #
      # @param old_zip [Zip::File]
      # @param new_zip [Zip::File]
      # @return [Array<ZipMetadataChange>]
      def diff_zip_metadata(old_zip, new_zip)
        old_entries = entry_map(old_zip)
        new_entries = entry_map(new_zip)

        (old_entries.keys & new_entries.keys).filter_map do |name|
          zip_metadata_change(name, old_entries[name], new_entries[name])
        end
      end

      def zip_metadata_change(name, old_entry, new_entry)
        diffs = entry_metadata_differences(old_entry, new_entry)

        ZipMetadataChange.new(part: name, differences: diffs) if diffs.any?
      end

      def entry_metadata_differences(old_entry, new_entry)
        diffs = {}
        if old_entry.compression_method != new_entry.compression_method
          diffs[:compression] = compression_diff(old_entry, new_entry)
        end
        add_text_and_time_differences(diffs, old_entry, new_entry)
        diffs
      end

      def add_text_and_time_differences(diffs, old_entry, new_entry)
        if text_entry?(old_entry) != text_entry?(new_entry)
          diffs[:internal_attr] = text_flag_diff(old_entry, new_entry)
        end
        if old_entry.time != new_entry.time
          diffs[:timestamp] = [old_entry.time.to_s, new_entry.time.to_s]
        end
      end

      def compression_diff(old_entry, new_entry)
        [compression_name(old_entry.compression_method),
         compression_name(new_entry.compression_method)]
      end

      def text_flag_diff(old_entry, new_entry)
        [text_entry?(old_entry) ? "text" : "binary",
         text_entry?(new_entry) ? "text" : "binary"]
      end

      def text_entry?(entry)
        entry.internal_file_attributes.anybits?(1)
      end

      # Validate OPC structure for both packages.
      #
      # @param old_zip [Zip::File]
      # @param new_zip [Zip::File]
      # @return [Array<OpcIssue>]
      def validate_opc(old_zip, new_zip)
        issues = []
        [%i[old old_zip], %i[new new_zip]].each do |label, zip_var|
          zip = binding.local_variable_get(zip_var)
          issues.concat(validate_opc_for(zip, label))
        end
        issues
      end

      # Validate OPC structure for a single package.
      #
      # @param zip [Zip::File]
      # @param label [Symbol] :old or :new
      # @return [Array<OpcIssue>]
      def validate_opc_for(zip, label)
        part_names = file_entry_names(zip)
        issues = missing_required_parts(part_names, label)

        ct_overrides = parse_content_types(zip)
        return issues << unparseable_content_types_issue(label) if ct_overrides.nil?

        issues.concat(parts_without_content_type(part_names, ct_overrides, label))
        issues.concat(orphan_content_types(ct_overrides, part_names, label))
        issues.concat(validate_relationships(zip, part_names, label))
      end

      def missing_required_parts(part_names, label)
        REQUIRED_PARTS.reject { |req| part_names.include?(req) }.map do |req|
          opc_issue(req, :error, :missing_part,
                    "Missing required part '#{req}' in #{label} package")
        end
      end

      def unparseable_content_types_issue(label)
        opc_issue("[Content_Types].xml", :error, :missing_content_type,
                  "[Content_Types].xml missing or unparseable in #{label} package")
      end

      # Only standard parts are reported; parts covered by a Default
      # entry are not tracked through the Override list.
      def parts_without_content_type(part_names, ct_overrides, label)
        part_names.filter_map do |part|
          next if part == "[Content_Types].xml"
          next if part.end_with?(".rels")
          next if ct_overrides.key?("/#{part}")
          next unless STANDARD_CONTENT_TYPES.key?(part)

          opc_issue(part, :warning, :missing_content_type,
                    "No content type override for '#{part}' in #{label} package")
        end
      end

      def orphan_content_types(ct_overrides, part_names, label)
        ct_overrides.keys.filter_map do |part_name|
          stripped = part_name.start_with?("/") ? part_name[1..] : part_name
          next if part_names.include?(stripped)

          opc_issue(stripped, :warning, :orphan_content_type,
                    "Content type entry for '#{stripped}' but part not found in #{label} package")
        end
      end

      def opc_issue(part, severity, category, description)
        OpcIssue.new(part: part, severity: severity, category: category, description: description)
      end

      # Validate that relationships point to existing parts.
      #
      # @param zip [Zip::File]
      # @param part_names [Set<String>]
      # @param label [Symbol]
      # @return [Array<OpcIssue>]
      def validate_relationships(zip, part_names, label)
        rels_xml = read_package_relationships(zip)
        return [] unless rels_xml

        broken_relationship_issues(rels_xml, part_names, label)
      end

      # nil when the package carries no readable _rels/.rels.
      def read_package_relationships(zip)
        zip.read("_rels/.rels")
      rescue StandardError => e
        Uniword.logger&.debug { "Relationships read failed: #{e.message}" }
        nil
      end

      def broken_relationship_issues(rels_xml, part_names, label)
        Moxml.parse(rels_xml).xpath("//xmlns:Relationship").filter_map do |rel|
          broken_relationship_issue(rel, part_names, label)
        end
      rescue Moxml::ParseError
        []
      end

      def broken_relationship_issue(rel, part_names, label)
        target = rel["Target"]&.sub(%r{^/}, "")
        return if target.nil? || part_names.include?(target)

        opc_issue(target, :warning, :broken_relationship,
                  "Relationship #{rel['Id']} targets '#{target}' but part not found in #{label} package")
      end

      # Parse [Content_Types].xml into a hash of PartName => ContentType.
      #
      # @param zip [Zip::File]
      # @return [Hash{String => String}, nil]
      def parse_content_types(zip)
        ct_xml = zip.read("[Content_Types].xml")
        doc = Moxml.parse(ct_xml)
        overrides = {}
        doc.xpath("//xmlns:Override").each do |node|
          overrides[node["PartName"]] = node["ContentType"]
        end
        overrides
      rescue StandardError => e
        Uniword.logger&.debug { "Content types parse failed: #{e.message}" }
        nil
      end

      # --- Structural comparison methods ---

      # Compare namespace declarations between two XML documents.
      #
      # @return [Array<XmlChange>]
      def diff_namespaces(part_name, old_doc, new_doc)
        old_ns = namespace_hash(old_doc.root)
        new_ns = namespace_hash(new_doc.root)

        [
          namespace_change(part_name, "Added", new_ns.keys - old_ns.keys),
          namespace_change(part_name, "Removed", old_ns.keys - new_ns.keys),
        ].compact
      end

      def namespace_change(part_name, verb, prefixes)
        return if prefixes.empty?

        XmlChange.new(
          part: part_name,
          category: :namespace,
          description: "#{verb} #{prefixes.size} namespace(s): #{namespace_names(prefixes).join(', ')}",
        )
      end

      def namespace_names(prefixes)
        prefixes.map { |p| p.empty? ? "xmlns" : "xmlns:#{p}" }
      end

      # Compare root element attributes.
      #
      # @return [Array<XmlChange>]
      def diff_root_attributes(part_name, old_doc, new_doc)
        old_attrs = attribute_hash(old_doc.root)
        new_attrs = attribute_hash(new_doc.root)

        [
          attribute_set_change(part_name, old_doc, "Added", new_attrs.keys - old_attrs.keys),
          attribute_set_change(part_name, old_doc, "Removed", old_attrs.keys - new_attrs.keys),
          *changed_attribute_changes(part_name, old_doc, old_attrs, new_attrs),
        ].compact
      end

      def attribute_set_change(part_name, old_doc, verb, attrs)
        return if attrs.empty?

        XmlChange.new(
          part: part_name,
          category: :attribute,
          description: "#{verb} #{attrs.size} attribute(s) on <#{old_doc.root.name}>: #{attrs.join(', ')}",
        )
      end

      def changed_attribute_changes(part_name, old_doc, old_attrs, new_attrs)
        (old_attrs.keys & new_attrs.keys).reject { |k| old_attrs[k] == new_attrs[k] }.map do |attr|
          XmlChange.new(
            part: part_name,
            category: :attribute,
            description: "Changed #{attr} on <#{old_doc.root.name}>: '#{old_attrs[attr]}' -> '#{new_attrs[attr]}'",
          )
        end
      end

      # Compare element counts between two XML documents.
      #
      # @return [Array<XmlChange>]
      def diff_element_counts(part_name, old_doc, new_doc)
        old_counts = element_counts(old_doc)
        new_counts = element_counts(new_doc)

        (old_counts.keys | new_counts.keys).sort.filter_map do |element|
          element_count_change(part_name, element, old_counts[element] || 0, new_counts[element] || 0)
        end
      end

      def element_count_change(part_name, element, old_count, new_count)
        return if old_count == new_count

        XmlChange.new(
          part: part_name,
          category: :element_count,
          description: "#{element}: #{old_count} -> #{new_count}",
        )
      end

      # --- Utility methods ---

      # Build a hash of entry name -> Zip::Entry for non-directory entries.
      #
      # @param zip [Zip::File]
      # @return [Hash{String => Zip::Entry}]
      def entry_map(zip)
        zip.entries.reject(&:directory?).to_h { |e| [e.name, e] }
      end

      # Human-readable compression method name.
      #
      # @param method [Integer]
      # @return [String]
      def compression_name(method)
        case method
        when 0 then "stored"
        when 8 then "deflated"
        else "unknown(#{method})"
        end
      end

      # Extract namespace prefix-to-URI mapping from an element.
      #
      # @param element [Moxml::Element]
      # @return [Hash{String => String}]
      def namespace_hash(element)
        return {} unless element

        result = {}
        element.namespaces.each do |ns|
          prefix = ns.prefix || ""
          result[prefix] = ns.uri
        end
        result
      end

      # Extract attribute name-to-value mapping from an element.
      #
      # @param element [Moxml::Element]
      # @return [Hash{String => String}]
      def attribute_hash(element)
        return {} unless element

        result = {}
        element.attributes.each do |attr|
          name = attr.name
          key = attr.namespace ? "#{attr.namespace.prefix}:#{name}" : name
          result[key] = attr.value
        end
        result
      end

      # Count elements by qualified name.
      #
      # @param doc [Moxml::Document]
      # @return [Hash{String => Integer}]
      def element_counts(doc)
        counts = Hash.new(0)
        doc.traverse do |node|
          next unless node.element?

          prefix = node.namespace&.prefix
          name = prefix ? "#{prefix}:#{node.name}" : node.name
          counts[name] += 1
        end
        counts
      end
    end
  end
end
