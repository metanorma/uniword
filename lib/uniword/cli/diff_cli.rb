# frozen_string_literal: true

require "thor"
require "json"
require "rainbow"

module Uniword
  # Diff subcommands for Uniword CLI.
  #
  # Provides commands for comparing two DOCX files at the document
  # level (text, formatting, structure) and package level (ZIP parts,
  # XML structure, OPC validation).
  class DiffCLI < Thor
    include CLIHelpers

    desc "compare OLD NEW", "Compare two DOCX files (document level)"
    long_desc <<~DESC
      Compare two DOCX files at the document level.

      Shows text changes, formatting changes, structural differences,
      metadata changes, and style differences using LCS paragraph alignment.

      Examples:
        $ uniword diff compare old.docx new.docx
        $ uniword diff compare old.docx new.docx --text-only
        $ uniword diff compare old.docx new.docx --json
        $ uniword diff compare old.docx new.docx --verbose
        $ uniword diff compare old.docx new.docx --part content
    DESC
    option "text-only", desc: "Compare text only, skip formatting",
                        type: :boolean, default: false
    option :json, desc: "Output as JSON", type: :boolean, default: false
    option :verbose, aliases: "-v", desc: "Show full text in changes",
                     type: :boolean, default: false
    option :part, desc: "Focus on specific part (styles/headers/content)",
                  type: :string
    def compare(old_path, new_path)
      result = document_diff_result(old_path, new_path)
      print_document_diff(result)
      exit result.empty? ? 0 : 1
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    desc "package OLD NEW", "Compare two DOCX files (package/ZIP level)"
    long_desc <<~DESC
      Compare two DOCX files at the structural/package level.

      Detects added/removed ZIP parts, XML namespace differences,
      attribute changes, element count differences, ZIP metadata
      differences (compression, text/binary flag, timestamps), and
      OPC validation issues (missing parts, content type mismatches).

      With --canon, also checks semantic XML equivalence using the
      Canon library, so byte-level changes that are semantically
      identical (whitespace, attribute order) are distinguished from
      real content changes.

      Examples:
        $ uniword diff package bad.docx repaired.docx
        $ uniword diff package bad.docx repaired.docx --canon
        $ uniword diff package bad.docx repaired.docx --json
        $ uniword diff package bad.docx repaired.docx --verbose
    DESC
    option :canon, desc: "Use Canon for semantic XML comparison",
                   type: :boolean, default: false
    option :json, desc: "Output as JSON", type: :boolean, default: false
    option :verbose, aliases: "-v", desc: "Show XML change details",
                     type: :boolean, default: false
    def package(old_path, new_path)
      validate_file_exists(old_path)
      validate_file_exists(new_path)

      result = package_diff_result(old_path, new_path)
      print_package_diff(result)
      exit result.empty? ? 0 : 1
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    desc "redline OLD NEW", "Create a tracked-changes (redline) DOCX"
    long_desc <<~DESC
      Compare two DOCX files and write the base document rewritten with
      tracked changes (w:ins / w:del runs), the way Word's Compare
      does. Paragraphs removed in NEW are wrapped in w:del with a
      deleted paragraph mark, paragraphs added in NEW arrive wrapped in
      w:ins with an inserted paragraph mark, and modified paragraphs
      carry their word-level delta as interleaved w:del / w:ins runs.

      The revision identity (author, date) is applied to every emitted
      change. Tables pass through unchanged.

      Examples:
        $ uniword diff redline old.docx new.docx -o redline.docx
        $ uniword diff redline old.docx new.docx --author Alice
        $ uniword diff redline old.docx new.docx --json
    DESC
    option :output, aliases: "-o", desc: "Output DOCX path",
                    type: :string
    option :author, desc: "Revision author for emitted changes",
                    type: :string, default: "uniword"
    option :date, desc: "Revision date (ISO 8601) for emitted changes",
                  type: :string
    option :json, desc: "Output summary as JSON", type: :boolean,
                  default: false
    def redline(old_path, new_path)
      validate_file_exists(old_path)
      validate_file_exists(new_path)

      result = redline_result(old_path, new_path)
      output = options[:output] || default_redline_path(old_path)
      result.document.save(output)
      print_redline_result(result, output)
    rescue StandardError => e
      handle_error(e)
    end

    private

    def document_diff_result(old_path, new_path)
      differ = Uniword::Diff::DocumentDiffer.new(
        load_document(old_path),
        load_document(new_path),
        options: build_differ_options,
      )
      differ.diff
    end

    def print_document_diff(result)
      formatter = Uniword::Diff::Formatter.new
      if options[:json]
        puts formatter.json(result)
      else
        puts formatter.terminal(result, verbose: options[:verbose])
      end
    end

    def package_diff_result(old_path, new_path)
      Uniword::Diff::PackageDiffer.new(
        old_path, new_path, canon: options[:canon]
      ).diff
    end

    def print_package_diff(result)
      if options[:json]
        puts result.to_json
      else
        puts format_package_diff(result, verbose: options[:verbose])
      end
    end

    def redline_result(old_path, new_path)
      Uniword::Diff::Redliner.new(
        load_document(old_path), load_document(new_path),
        author: options[:author], date: options[:date]
      ).redline
    end

    def print_redline_result(result, output)
      if options[:json]
        puts result.to_json
      else
        puts Rainbow("  Redline written to #{output}").green.bright
        puts "  #{result.summary}"
      end
    end

    # Build options hash for DocumentDiffer from CLI options.
    #
    # @return [Hash]
    def build_differ_options
      {
        text_only: options["text-only"],
        part: options[:part],
      }
    end

    # Default redline output path: base name of OLD with a .redline
    # suffix, e.g. contract.docx -> contract.redline.docx.
    def default_redline_path(old_path)
      dirname = File.dirname(old_path)
      basename = File.basename(old_path, ".*")
      File.join(dirname, "#{basename}.redline.docx")
    end

    def validate_file_exists(path)
      return if File.exist?(path)

      say(Rainbow("  File not found: #{path}").red.bright)
      exit 1
    end

    # Format a PackageDiffResult for terminal output.
    def format_package_diff(result, verbose:)
      lines = []
      append_package_header(lines, result)
      append_opc_issues(lines, result.opc_issues)
      append_part_sections(lines, result)
      append_modified_parts(lines, result.modified_parts, verbose) if result.modified_parts.any?
      if verbose && result.zip_metadata_changes.any?
        append_zip_metadata_changes(lines, result.zip_metadata_changes)
      end
      lines.join
    end

    def append_package_header(lines, result)
      lines << "Package diff: #{File.basename(result.old_path)} -> " \
               "#{File.basename(result.new_path)}\n"
      lines << "  #{result.summary}\n"
    end

    def append_opc_issues(lines, issues)
      return if issues.empty?

      lines << "\n  OPC validation:\n"
      issues.each do |issue|
        marker = issue.severity == :error ? "!!" : "??"
        lines << "    #{marker} [#{issue.category}] #{issue.description}\n"
      end
    end

    def append_part_sections(lines, result)
      unless result.added_parts.empty?
        append_part_section(lines, "Added parts", "+", result.added_parts)
      end
      return if result.removed_parts.empty?

      append_part_section(lines, "Removed parts", "-", result.removed_parts)
    end

    def append_part_section(lines, title, sign, parts)
      lines << "\n  #{title}:\n"
      parts.each { |part| lines << "    #{sign} #{part}\n" }
    end

    def append_modified_parts(lines, parts, verbose)
      lines << "\n  Modified parts:\n"
      parts.each { |part| append_modified_part(lines, part, verbose) }
    end

    def append_modified_part(lines, part, verbose)
      lines << modified_part_line(part)
      lines << "      canon: #{part.canon_summary}\n" if canon_differs?(part)
      append_part_changes(lines, part) if verbose
    end

    def modified_part_line(part)
      "    ~ #{part.name} " \
        "(#{part.old_size} -> #{part.new_size} bytes, " \
        "#{size_delta_text(part)})#{canon_tag(part)}\n"
    end

    def append_part_changes(lines, part)
      return unless part.changes.any?

      part.changes.each do |change|
        lines << "      [#{change.category}] #{change.description}\n"
      end
    end

    def size_delta_text(part)
      delta = part.size_delta
      delta.positive? ? "+#{delta}" : delta.to_s
    end

    def canon_tag(part)
      if part.canon_equivalent == true
        " [canon: equivalent]"
      elsif part.canon_equivalent == false
        " [canon: DIFFERENT]"
      end
    end

    def canon_differs?(part)
      part.canon_summary && part.canon_equivalent == false
    end

    def append_zip_metadata_changes(lines, changes)
      lines << "\n  ZIP metadata differences:\n"
      changes.each do |change|
        change.differences.each do |key, (old_val, new_val)|
          lines << "    #{change.part}: #{key} #{old_val} -> #{new_val}\n"
        end
      end
    end
  end
end
