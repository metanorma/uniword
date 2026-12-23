# frozen_string_literal: true

require "thor"
require "rainbow"

module Uniword
  # Command-line interface for Uniword.
  #
  # Provides commands for document conversion, inspection, validation,
  # building, checking, batch processing, metadata, and verification.
  #
  # Subcommands:
  # - theme → ThemeCLI
  # - styleset → StyleSetCLI
  # - resources → ResourcesCLI
  class CLI < Thor
    include CLIHelpers

    # Valid values for `check --type`.
    CHECK_TYPES = %w[all quality accessibility].freeze

    # CLI option → core property setter.
    METADATA_SETTERS = {
      "set-title" => ->(cp, v) { cp.title = v },
      "set-author" => ->(cp, v) { cp.creator = v },
      "set-subject" => ->(cp, v) { cp.subject = v },
      "set-keywords" => ->(cp, v) { cp.keywords = v },
      "set-description" => ->(cp, v) { cp.description = v },
    }.freeze
    Ractor.make_shareable(METADATA_SETTERS)

    # [display label, JSON key, blank placeholder]
    METADATA_FIELDS = [
      ["Title", :title, "(none)"],
      ["Author", :author, "(none)"],
      ["Subject", :subject, "(none)"],
      ["Keywords", :keywords, "(none)"],
      ["Description", :description, "(none)"],
      ["Modified by", :last_modified_by, "(none)"],
      ["Revision", :revision, "(none)"],
      ["Created", :created, "(unknown)"],
      ["Modified", :modified, "(unknown)"],
    ].freeze
    Ractor.make_shareable(METADATA_FIELDS)

    desc "convert INPUT OUTPUT", "Convert document between formats"
    long_desc <<~DESC
      Convert a document from one format to another.

      Supported formats: DOCX, DOCM, DOTX, DOTM, MHTML/MHT, HTML

      Use "-" as OUTPUT to write to stdout (binary formats print raw
      bytes; pipe or redirect them).

      Examples:
        $ uniword convert input.docx output.mhtml
        $ uniword convert input.mhtml output.docx --verbose
        $ uniword convert input.html output.docx
        $ uniword convert input.docx output.html
        $ uniword convert input.docx - > converted.docx
    DESC
    option :from, aliases: "-f", desc: "Input format (docx/mhtml/html)",
                  type: :string
    option :to, aliases: "-t", desc: "Output format (docx/mhtml/html)",
                type: :string
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def convert(input_path, output_path)
      announce_conversion(input_path, output_path)
      doc = convert_document(input_path)
      report_convert_load(doc) if options[:verbose]
      save_converted(doc, output_path)
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    no_commands do
      def save_converted(doc, output_path)
        doc.save(output_path, format: convert_format(options[:to]))
        say "Conversion complete!", :green if options[:verbose]
      end
    end

    no_commands do
      def announce_conversion(input_path, output_path)
        return unless options[:verbose]

        say "Converting #{input_path} to #{output_path}...", :green
      end

      def convert_document(input_path)
        DocumentFactory.from_file(input_path, format: convert_format(options[:from]))
      end

      # nil options collapse to :auto.
      def convert_format(option)
        option&.to_sym || :auto
      end
    end

    desc "info FILE", "Display document information"
    long_desc <<~DESC
      Display detailed information about a document.

      Examples:
        $ uniword info document.docx
        $ uniword info report.mhtml --verbose
    DESC
    option :verbose, aliases: "-v", desc: "Show detailed information", type: :boolean,
                     default: false
    option :json, type: :boolean, default: false,
                  desc: "Output statistics as JSON (machine-readable)"
    def info(path)
      format = ::Uniword::FormatDetector.new.detect(path)
      doc = load_document(path)
      return report_info_json(path, format, doc) if options[:json]

      print_info_overview(path, format, doc)
      say "\nAnalysis complete!", :green
    rescue StandardError => e
      handle_error(e)
    end

    no_commands do
      def print_info_overview(path, format, doc)
        say "Analyzing #{path}...", :green
        say "\nFormat: #{format.to_s.upcase}", :cyan
        report_info_stats(doc)
        display_verbose_info(doc) if options[:verbose]
      end
    end

    desc "repair INPUT OUTPUT", "Repair a document and report the fixes"
    long_desc <<~DESC
      Load a document, run the save-time Reconciler over it, and write a
      repaired copy: dangling references are stripped, missing required
      parts are rebuilt, relationship issues are normalized, and the
      result is verified by the write-time integrity gate. Every repair
      is reported (code, part, message).

      Examples:
        $ uniword repair broken.docx fixed.docx
        $ uniword repair broken.docx fixed.docx --verbose
    DESC
    option :verbose, aliases: "-v", desc: "Show every applied fix",
                     type: :boolean, default: false
    def repair(input_path, output_path)
      say "Loading #{input_path}...", :green

      fixes = repair_file(input_path, output_path)
      report_repairs(fixes)
      say "Saved to #{output_path}", :green
    rescue Uniword::ValidationError => e
      report_unrepairable(e)
    rescue StandardError => e
      handle_error(e)
    end

    no_commands do
      def report_unrepairable(error)
        say "Repair failed — the document has issues the Reconciler " \
            "cannot fix:", :red
        error.issues.each { |issue| say "  #{issue.code}: #{issue.message}", :red }
        exit 1
      end
    end

    desc "validate FILE", "Validate document structure"
    long_desc <<~DESC
      Validate a document's structure and check for common issues.

      Examples:
        $ uniword validate document.docx
        $ uniword validate report.mhtml --verbose
    DESC
    option :verbose, aliases: "-v", desc: "Show detailed validation results", type: :boolean,
                     default: false
    option :json, type: :boolean, default: false,
                  desc: "Output the validation report as JSON (machine-readable)"
    def validate(path)
      doc = load_document(path)
      issues = run_validation_engine(doc)
      return report_validate_json(path, issues) if options[:json]

      print_validation_report(path, doc, issues)
      exit 1 if issues.any?(&:error?)
    rescue StandardError => e
      handle_error(e)
    end

    no_commands do
      def print_validation_report(path, doc, issues)
        say "Validating #{path}...", :green
        say "File format is valid", :green

        report_validation_issues(issues)
        report_content_presence(doc)

        display_detailed_validation(doc) if options[:verbose]
        say "\nValidation complete!", :green
      end
    end

    desc "build TEMPLATE OUTPUT", "Build document from a .docx template"
    long_desc <<~DESC
      Build a document by filling a .docx template with data.

      Examples:
        $ uniword build template.docx output.docx --data data.yml
        $ uniword build template.docx output.docx --set title="My Report"
    DESC
    option :data, desc: "Path to YAML or JSON data file", type: :string
    option "set", desc: "Set variable (key=value)", type: :array, default: []
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def build(template_path, output_path)
      verify_build_template!(template_path)
      template = Uniword::Template::Template.load(template_path)
      announce_template(template_path, template)

      template.render(load_build_data).save(output_path)
      say("Built document: #{output_path}", :green)
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    no_commands do
      def announce_template(template_path, template)
        return unless options[:verbose]

        say("Loaded template: #{template_path}", :cyan)
        say("  Markers found: #{template.markers.count}")
      end
    end

    desc "check FILE", "Run accessibility and quality checks on a document"
    long_desc <<~DESC
      Run document quality and accessibility checks.

      Exits 1 when any report has error-level findings.

      Examples:
        $ uniword check document.docx
        $ uniword check document.docx --type accessibility
        $ uniword check document.docx --json
    DESC
    option :type, desc: "Check type (quality/accessibility/all)", type: :string,
                  default: "all"
    option :verbose, aliases: "-v", desc: "Show detailed results", type: :boolean,
                     default: false
    option :json, desc: "Output JSON report", type: :boolean, default: false
    def check(path)
      verify_check_type!(options[:type])
      reports = run_checkers(load_document(path), options[:type])
      print_check_results(reports)

      exit 1 if reports.values.any? { |report| !report.valid? }
    rescue StandardError => e
      handle_error(e)
    end

    desc "batch PATTERN OUTPUT_DIR",
         "Batch convert documents matching a glob pattern"
    long_desc <<~DESC
      Convert multiple documents matching a file glob pattern.

      Examples:
        $ uniword batch "docs/*.html" output/
        $ uniword batch "*.mhtml" converted/ --format docx
    DESC
    option :format, aliases: "-f", desc: "Output format (docx/mhtml)", type: :string,
                    default: "docx"
    option :verbose, aliases: "-v", desc: "Verbose output", type: :boolean,
                     default: false
    def batch(pattern, output_dir)
      prepare_batch_output(output_dir)
      files = Dir.glob(pattern)
      return say("No files found matching '#{pattern}'", :yellow) if files.empty?

      say("Processing #{files.count} files...", :green) if options[:verbose]
      report_batch_results(batch_convert_files(files, output_dir))
    rescue StandardError => e
      say "Error: #{e.message}", :red
      exit 1
    end

    no_commands do
      def prepare_batch_output(output_dir)
        require "fileutils"
        FileUtils.mkdir_p(output_dir)
      end

      def report_batch_results(success, errors)
        say("\nBatch complete: #{success} converted, #{errors.count} errors",
            :green)
        errors.each { |e| say("  - #{e}", :red) } unless errors.empty?
      end
    end

    desc "metadata FILE", "Display or edit document metadata"
    long_desc <<~DESC
      Display document metadata. Use --set-title, --set-author, etc. to update.

      Examples:
        $ uniword metadata document.docx
        $ uniword metadata document.docx --set-title "Annual Report"
        $ uniword metadata document.docx --json
    DESC
    option "set-title", type: :string, desc: "Set document title"
    option "set-author", type: :string, desc: "Set document author"
    option "set-subject", type: :string, desc: "Set document subject"
    option "set-keywords", type: :string, desc: "Set document keywords"
    option "set-description", type: :string, desc: "Set document description"
    option :json, desc: "Output as JSON", type: :boolean, default: false
    option :output, aliases: "-o", desc: "Output file (required when setting metadata)",
                    type: :string
    def metadata(path)
      doc = load_document(path)
      core_properties = doc.core_properties

      return save_metadata_updates(doc) if apply_metadata_updates(core_properties)

      display_metadata(core_properties)
    rescue StandardError => e
      handle_error(e)
    end

    no_commands do
      def save_metadata_updates(doc)
        output_path = options[:output]
        unless output_path
          say("Error: --output is required when setting metadata", :red)
          exit 1
        end
        doc.save(output_path)
        say("Metadata updated and saved to #{output_path}", :green)
      end
    end

    desc "verify FILE", "Verify DOCX against OPC and XSD schemas"
    long_desc <<~DESC
      Perform comprehensive DOCX verification across three layers:

      1. OPC Package -- ZIP integrity, content types, relationships
      2. XSD Schema -- XML schema validation (namespace-aware)
      3. Word Document -- semantic checks

      Examples:
        $ uniword verify document.docx
        $ uniword verify document.docx --verbose
        $ uniword verify document.docx --xsd
    DESC
    option :verbose, aliases: "-v", desc: "Show detailed issue listing",
                     type: :boolean, default: false
    option :json, desc: "Output JSON report", type: :boolean, default: false
    option :yaml, desc: "Output YAML report", type: :boolean, default: false
    option :xsd, desc: "Enable XSD schema validation", type: :boolean,
                 default: false
    def verify(path)
      verify_verify_path!(path)

      orchestrator = Uniword::Validation::VerifyOrchestrator.new(xsd_validation: options[:xsd])
      report = orchestrator.verify(path)
      print_verify_report(report)

      exit(report.valid ? 0 : 1)
    rescue StandardError => e
      say(Rainbow("  Error: #{e.message}").red.bright)
      exit 1
    end

    no_commands do
      def verify_verify_path!(path)
        return if File.exist?(path)

        say(Rainbow("  File not found: #{path}").red.bright)
        exit 1
      end

      def print_verify_report(report)
        if options[:json]
          puts report.to_json
        elsif options[:yaml]
          puts verify_report_yaml(report)
        else
          formatter = Uniword::Validation::Report::TerminalFormatter.new
          puts formatter.format(report, verbose: options[:verbose])
        end
      end

      def verify_report_yaml(report)
        require "yaml"
        YAML.dump(JSON.parse(report.to_json))
      end
    end

    desc "version", "Show Uniword version"
    def version
      say "Uniword version #{Uniword::VERSION}", :green
    end

    desc "completions [SHELL]", "Print shell completion script (bash|zsh|fish)"
    long_desc <<~DESC
      Print a self-contained shell completion script.

      Install:
        $ uniword completions bash >> ~/.bashrc
        $ uniword completions zsh >> ~/.zshrc
        $ uniword completions fish > ~/.config/fish/completions/uniword.fish
    DESC
    def completions(shell = "bash")
      require "uniword/cli/completions"
      puts Cli::Completions.script(shell, root: self.class)
    rescue ArgumentError => e
      handle_error(e)
    end

    desc "redact INPUT OUTPUT", "Redact PII patterns from a document"
    long_desc <<~DESC
      Replace PII patterns (SSN, email, phone, credit card, IPv4)
      with [REDACTED] across the document. Compliance use case Word
      cannot serve.

      Scopes: body, headers, footers, footnotes, endnotes, comments,
      styles, all (default). Pass --scope multiple times to combine.

      Examples:
        $ uniword redact report.docx redacted.docx
        $ uniword redact report.docx redacted.docx --pattern ssn --pattern email
        $ uniword redact report.docx redacted.docx --scope body --verbose
    DESC
    option :pattern, type: :array, default: [:pii],
                     desc: "Pattern(s): pii (default), ssn, email, " \
                           "phone, credit_card, ipv4"
    option :scope, type: :array, default: [:all],
                   desc: "Scope(s): body, headers, footers, footnotes, " \
                         "endnotes, comments, styles, all"
    option :verbose, aliases: "-v", type: :boolean, default: false,
                     desc: "Show per-pattern counts"
    def redact(input_path, output_path)
      validate_redact_options!
      doc = load_document(input_path)
      result = doc.redact(
        patterns: resolve_redact_patterns(options[:pattern]),
        scope: expand_scopes(options[:scope]),
      )
      finish_redaction(doc, result, output_path)
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    no_commands do
      def validate_redact_options!
        validate_scopes!(options[:scope])
        validate_redact_patterns!(options[:pattern])
      end

      def finish_redaction(doc, result, output_path)
        report_redactions(result)
        say "Redacted #{result.count} match(es) in #{output_path}", :green
        doc.save(output_path)
      end

      def report_redactions(result)
        return unless options[:verbose]

        say "Redactions by pattern:", :cyan
        result.by_pattern.each do |name, count|
          say "  #{name}: #{count}" if count.positive?
        end
      end
    end

    desc "find-replace INPUT OUTPUT PATTERN REPLACEMENT",
         "Find and replace text across document parts"
    long_desc <<~DESC
      Replace every non-overlapping match of PATTERN with REPLACEMENT
      across the configured document parts -- Word's Home → Replace
      dialog as a one-shot CLI command.

      Scopes: body, headers, footers, footnotes, endnotes, comments,
      styles, all (default). Pass --scope multiple times to combine.

      Examples:
        $ uniword find-replace report.docx out.docx "Acme" "MegaCorp"
        $ uniword find-replace report.docx out.docx 'Chapter (\\d+)' 'Ch. \\1' --regex
        $ uniword find-replace report.docx out.docx "DRAFT" "FINAL" --scope headers --scope footers
        $ uniword find-replace report.docx out.docx "foo" "bar" --ignore-case --verbose
    DESC
    option :scope, type: :array, default: [:all],
                   desc: "Scope(s): body, headers, footers, footnotes, " \
                         "endnotes, comments, styles, all"
    option :regex, type: :boolean, default: false,
                   desc: "Treat PATTERN as a regular expression"
    option :ignore_case, type: :boolean, default: false,
                         desc: "Case-insensitive match (plain-string mode)"
    option :verbose, aliases: "-v", type: :boolean, default: false,
                     desc: "Show per-scope counts"
    def find_replace(input_path, output_path, pattern, replacement)
      validate_find_replace!(pattern)
      doc = load_document(input_path)
      result = run_find_replace(doc, pattern, replacement, expand_scopes(options[:scope]))
      finish_find_replace(doc, result, output_path)
    rescue StandardError => e
      handle_error(e, verbose: options[:verbose])
    end

    no_commands do
      def validate_find_replace!(pattern)
        validate_scopes!(options[:scope])
        validate_regex!(pattern) if options[:regex]
      end
    end

    no_commands do
      def finish_find_replace(doc, result, output_path)
        report_find_replacements(result)
        say "Replaced #{result.count} match(es) in #{output_path}", :green
        doc.save(output_path)
      end

      def report_find_replacements(result)
        return unless options[:verbose]

        say "Replacements by scope:", :cyan
        result.by_scope.each do |scope_name, count|
          say "  #{scope_name}: #{count}" if count.positive?
        end
      end
    end

    desc "to md|adoc INPUT", "Convert a DOCX to Markdown or AsciiDoc"
    long_desc <<~DESC
      Convert a Word document to a plain-text editing format -- Markdown
      or AsciiDoc -- through the Ceradoc CoreModel bridge.

      Carried: headings h1-h6, paragraphs, bold/italic/underline/
      strikethrough, lists, tables with header rows, links, bookmarks.
      Dropped or degraded features (headers/footers, comments, tracked
      changes, SDTs, math, images, footnotes) are reported; --strict
      fails instead of losing them.

      Examples:
        $ uniword to md report.docx
        $ uniword to adoc report.docx -o report.adoc
        $ uniword to md report.docx -o - --strict
    DESC
    option :output, aliases: "-o", type: :string,
                    desc: "Output path ('-' for stdout; " \
                          "default: <input>.md/.adoc)"
    option :strict, type: :boolean, default: false,
                    desc: "Fail when fidelity loss would occur"
    option :json, type: :boolean, default: false,
                  desc: "Report as JSON (requires an output file)"
    def to(format, input_path)
      validate_plain_text_json!
      result = Cli::PlainTextCommand.convert_to(format, input_path, strict: options[:strict])
      output_path = options[:output] || Cli::PlainTextCommand.default_output(
        input_path, Cli::PlainTextCommand.extension_for(format)
      )
      Cli::PlainTextCommand.write_text(result, output_path)
      report_plain_text(result, input_path, output_path)
    rescue StandardError => e
      handle_error(e)
    end

    desc "from md|adoc INPUT", "Convert Markdown or AsciiDoc to a DOCX"
    long_desc <<~DESC
      Convert a Markdown or AsciiDoc file to a Word document through
      the Ceradoc CoreModel bridge. Headings become Heading styles,
      lists get numbering, tables keep their header rows, and
      AsciiDoc links become real hyperlinks.

      Examples:
        $ uniword from md notes.md
        $ uniword from adoc report.adoc -o report.docx
        $ uniword from md notes.md --json
    DESC
    option :output, aliases: "-o", type: :string,
                    desc: "Output DOCX path (default: <input>.docx)"
    option :strict, type: :boolean, default: false,
                    desc: "Fail when fidelity loss would occur"
    option :json, type: :boolean, default: false,
                  desc: "Report as JSON"
    def from(format, input_path)
      result = Cli::PlainTextCommand.convert_from(format, input_path, strict: options[:strict])
      output_path = options[:output] || Cli::PlainTextCommand.default_output(input_path, ".docx")
      result.document.save(output_path)
      report_plain_text(result, input_path, output_path)
    rescue StandardError => e
      handle_error(e)
    end

    # Register subcommands
    desc "theme SUBCOMMAND", "Manage document themes"
    subcommand "theme", ThemeCLI

    desc "fonts SUBCOMMAND", "Replace font families in documents"
    subcommand "fonts", FontsCLI

    desc "page SUBCOMMAND", "Page setup (size, orientation, margins)"
    subcommand "page", PageCLI

    desc "styles SUBCOMMAND", "Inspect document styles"
    subcommand "styles", StylesCLI

    desc "styleset SUBCOMMAND", "Manage document StyleSets"
    subcommand "styleset", StyleSetCLI

    desc "resources SUBCOMMAND", "Manage Word resources"
    subcommand "resources", ResourcesCLI

    desc "generate INPUT OUTPUT", "Generate DOCX from structured text"
    subcommand "generate", GenerateCLI

    desc "review SUBCOMMAND", "Review comments and tracked changes"
    subcommand "review", ReviewCLI

    desc "comments SUBCOMMAND", "Manage document comments"
    subcommand "comments", CommentsCLI

    desc "revisions SUBCOMMAND",
         "Tracked changes (alias of review changes/accept/reject)"
    subcommand "revisions", RevisionsCLI

    desc "diff SUBCOMMAND", "Compare two DOCX files"
    subcommand "diff", DiffCLI

    desc "toc SUBCOMMAND", "Generate and manage table of contents"
    subcommand "toc", TocCLI

    desc "images SUBCOMMAND", "Manage images in documents"
    subcommand "images", ImagesCLI

    desc "spellcheck SUBCOMMAND", "Spell and grammar checking"
    subcommand "spellcheck", SpellcheckCLI

    desc "template SUBCOMMAND", "Manage document templates"
    subcommand "template", TemplateCLI

    desc "headers SUBCOMMAND", "Manage headers and footers"
    subcommand "headers", HeadersCLI

    desc "watermark SUBCOMMAND", "Manage watermarks"
    subcommand "watermark", WatermarkCLI

    desc "protect SUBCOMMAND", "Manage document protection"
    subcommand "protect", ProtectCLI

    # Fix codes that are routine normalization, applied on every save
    # regardless of document health (package structure, properties,
    # default styles) — not evidence of a broken document.
    BASELINE_FIX_CODES = %w[R1 R6 R7 R8 R14 R24].freeze

    private

    # -- plain-text (to/from) helpers -----------------------------------

    # -- convert/info reporting helpers -------------------------------

    def report_convert_load(doc)
      say "  Loaded document:", :cyan
      say "    Paragraphs: #{doc.paragraphs.count}"
      say "    Tables: #{doc.tables.count}"
      say "    Styles: #{doc.styles_configuration&.styles&.count || 0}"
    end

    def report_info_json(path, format, doc)
      require "json"
      stats = {
        path: path,
        format: format.to_s.upcase,
        paragraphs: doc.paragraphs.count,
        tables: doc.tables.count,
        text_length: doc.text.length,
        styles: doc.styles_configuration&.styles&.count || 0,
      }
      puts JSON.pretty_generate(stats)
    end

    def batch_convert_files(files, output_dir)
      success = 0
      errors = []
      files.each do |input_path|
        outcome = batch_convert_one(input_path, output_dir)
        outcome[:ok] ? success += 1 : errors << outcome[:error]
      end
      [success, errors]
    end

    def batch_convert_one(input_path, output_dir)
      output_path = batch_output_path(input_path, output_dir)
      convert_batch_file(input_path, output_path)
      announce_batch_file(input_path, output_path) if options[:verbose]
      { ok: true }
    rescue StandardError => e
      say("  Error: #{File.basename(input_path)}: #{e.message}", :red) if
        options[:verbose]
      { ok: false, error: "#{File.basename(input_path)}: #{e.message}" }
    end

    def convert_batch_file(input_path, output_path)
      DocumentFactory.from_file(input_path)
        .save(output_path, format: options[:format].to_sym)
    end

    def announce_batch_file(input_path, output_path)
      say("  #{File.basename(input_path)} -> #{File.basename(output_path)}")
    end

    def batch_output_path(input_path, output_dir)
      basename = File.basename(input_path, ".*")
      ext = options[:format] == "mhtml" ? ".mhtml" : ".docx"
      File.join(output_dir, "#{basename}#{ext}")
    end

    def verify_build_template!(template_path)
      return if File.exist?(template_path)

      say("Template not found: #{template_path}", :red)
      exit 1
    end

    def verify_check_type!(check_type)
      return if CHECK_TYPES.include?(check_type)

      say("Unknown check type: #{check_type} " \
          "(valid: #{CHECK_TYPES.join(', ')})", :red)
      exit 1
    end

    def print_check_results(reports)
      options[:json] ? report_check_json(reports) : display_check_reports(reports)
    end

    def run_checkers(doc, check_type)
      reports = {}
      if %w[all quality].include?(check_type)
        reports[:quality] = Quality::DocumentChecker.new.check(doc)
      end
      if %w[all accessibility].include?(check_type)
        reports[:accessibility] =
          Accessibility::AccessibilityChecker.new.check(doc)
      end
      reports
    end

    def report_check_json(reports)
      require "json"
      output = reports.transform_values do |report|
        { valid: report.valid?, issues: report.violations.count }
      end
      puts JSON.pretty_generate(output)
    end

    def run_validation_engine(doc)
      Uniword::Validation::Engine.run(
        Uniword::Validation::Rules::ModelContext.new(doc),
      )
    end

    def report_validate_json(path, issues)
      require "json"
      puts JSON.pretty_generate(
        path: path,
        valid: issues.none?(&:error?),
        issues: issues.map { |i|
          { code: i.code, severity: i.severity,
            part: i.part, message: i.message }
        },
      )
    end

    def report_info_stats(doc)
      say "\nDocument Statistics:", :cyan
      say "  Paragraphs: #{doc.paragraphs.count}"
      say "  Tables: #{doc.tables.count}"
      say "  Text length: #{doc.text.length} characters"
      print_styles_line(doc)
    end

    def print_styles_line(doc)
      return unless doc.styles_configuration&.styles&.any?

      say "  Styles: #{doc.styles_configuration.styles.count}"
    end

    # --json pairs with an output file; stdout text and a JSON report
    # cannot share the stream.
    def validate_plain_text_json!
      return unless options[:json] && options[:output] == "-"

      say("Error: --json cannot be combined with '-o -'", :red)
      exit 1
    end

    def report_plain_text(result, input_path, output_path)
      if options[:json]
        require "json"
        puts JSON.pretty_generate(
          result.to_h.merge(input: input_path, output: output_path),
        )
        return
      end

      say result.summary, result.clean? ? :green : :yellow
      destination = output_path == "-" ? "stdout" : output_path
      say "Converted #{input_path} -> #{destination}", :green
    end

    # -- find-replace helpers -------------------------------------------

    # Normalize --scope arguments. `[:all]` collapses to `:all`; any
    # combination of named scopes stays as an array.
    #
    # @param scopes [Array<Symbol>]
    # @return [Symbol, Array<Symbol>]
    def expand_scopes(scopes)
      return :all if scopes.nil? || scopes.empty?

      symbols = scopes.map(&:to_sym)
      return :all if symbols.include?(:all)

      symbols
    end

    def validate_scopes!(scopes)
      valid = ["all"] + Uniword::FindReplace::Engine::ALL_SCOPES.map(&:to_s)
      unknown = Array(scopes).map(&:to_s) - valid
      return if unknown.empty?

      say("Unknown scope: #{unknown.join(', ')} " \
          "(valid: #{valid.join(', ')})", :red)
      exit 1
    end

    def validate_regex!(pattern)
      Regexp.new(pattern)
    rescue RegexpError => e
      say("Invalid regular expression: #{e.message}", :red)
      exit 1
    end

    def validate_redact_patterns!(names)
      valid = [:pii] + Uniword::Redact::PatternLibrary.all.map(&:name)
      unknown = Array(names).map(&:to_sym) - valid
      return if unknown.empty?

      say("Unknown pattern: #{unknown.join(', ')} " \
          "(valid: #{valid.join(', ')})", :red)
      exit 1
    end

    # Build the right matcher from --regex flag and run the engine.
    def run_find_replace(doc, pattern, replacement, scopes)
      matcher = build_find_replace_matcher(pattern, replacement)
      Uniword::FindReplace::Engine.new(document: doc, matcher: matcher,
                                       scopes: scopes).run
    end

    # Translate --pattern args (`pii`, `ssn`, ...) into a list of
    # Redact::Pattern objects via PatternLibrary.
    #
    # @param names [Array<Symbol>]
    # @return [Array<Uniword::Redact::Pattern>]
    def resolve_redact_patterns(names)
      symbols = Array(names).map(&:to_sym)
      return :pii if symbols == [:pii]

      Uniword::Redact::PatternLibrary.select(symbols)
    end

    def build_find_replace_matcher(pattern, replacement)
      if options[:regex]
        Uniword::FindReplace::RegexMatcher.new(pattern: pattern,
                                               replacement: replacement)
      else
        Uniword::FindReplace::StringMatcher.new(
          pattern: pattern,
          replacement: replacement,
          ignore_case: options[:ignore_case],
        )
      end
    end

    # Report substantive repairs; routine normalization is summarized
    # separately so a healthy document does not look "repaired".
    def report_repairs(fixes)
      substantive = substantive_fixes(fixes)
      baseline = fixes.size - substantive.size

      return report_consistent(baseline) if substantive.empty?

      say "Applied #{substantive.size} repair(s):", :green
      summarize_fixes(substantive)
      say "(plus #{baseline} routine normalization(s))", :cyan
      substantive.each { |fix| say "  #{fix}" } if options[:verbose]
    end

    def substantive_fixes(fixes)
      fixes.reject { |fix| BASELINE_FIX_CODES.include?(fix.code) }
    end

    def report_consistent(baseline)
      say "No repairs needed — document consistent " \
          "(#{baseline} routine normalization(s)).", :green
    end

    # Load, reconcile, and save; return the reconciler's fix report.
    def repair_file(input_path, output_path)
      package = Docx::Package.from_file(input_path)
      package.to_file(output_path)
      package.applied_fixes
    end

    # Print a one-line count per fix code (full list with --verbose).
    def summarize_fixes(fixes)
      fixes.group_by(&:code).sort.each do |code, group|
        say "  #{code} ×#{group.size}: #{group.first.message}"
      end
    end

    def display_verbose_info(doc)
      say "\nDetailed Information:", :cyan
      print_first_paragraphs(doc)
      print_table_summary(doc)
    end

    def print_first_paragraphs(doc)
      return unless doc.paragraphs.any?

      say "  First paragraphs:"
      doc.paragraphs.first(3).each_with_index do |para, i|
        text = para.text[0..80]
        text += "..." if para.text.length > 80
        say "    #{i + 1}. #{text}"
      end
    end

    def print_table_summary(doc)
      return unless doc.tables.any?

      say "  Tables:"
      doc.tables.each_with_index do |table, i|
        say "    #{i + 1}. #{table.row_count} rows x #{table.column_count} columns"
      end
    end

    # Print validation issues grouped by severity.
    def report_validation_issues(issues)
      errors = issues.select(&:error?)
      if errors.empty?
        say "Document structure is valid", :green
      else
        say "Document has structural errors:", :red
        errors.each { |issue| say "  [#{issue.code}] #{issue.message}", :red }
      end

      issues.select(&:warning?).each do |issue|
        say "  [#{issue.code}] #{issue.message}", :yellow
      end
    end

    # Print whether the document contains any content.
    def report_content_presence(doc)
      if doc.paragraphs.any? || doc.tables.any?
        say "Document contains content", :green
      else
        say "Document appears to be empty", :yellow
      end
    end

    def display_detailed_validation(doc)
      say "\nDetailed Validation:", :cyan
      report_empty_paragraphs(doc)
      report_empty_tables(doc)
    end

    def report_empty_paragraphs(doc)
      empty_paras = doc.paragraphs.count(&:empty?)
      if empty_paras.positive?
        say "  #{empty_paras} empty paragraph(s) found", :yellow
      else
        say "  All paragraphs have content", :green
      end
    end

    def report_empty_tables(doc)
      return unless doc.tables.any?

      empty_tables = doc.tables.count(&:empty?)
      if empty_tables.positive?
        say "  #{empty_tables} empty table(s) found", :yellow
      else
        say "  All tables have content", :green
      end
    end

    def display_check_reports(reports)
      reports.each { |type, report| display_check_report(type, report) }
    end

    def display_check_report(type, report)
      label = type.to_s.capitalize
      if report.valid?
        say("#{label}: No issues found", :green)
        return
      end

      say("#{label}: #{report.violations.count} issue(s) found", :yellow)
      return unless options[:verbose]

      report.violations.each do |violation|
        say("  - #{violation.message}", :yellow)
      end
    end

    def load_build_data
      data = load_build_data_file || {}
      options["set"].each do |pair|
        key, value = pair.split("=", 2)
        data[key] = value if key && value
      end
      data
    end

    def load_build_data_file
      return unless options[:data]

      path = options[:data]
      unless File.exist?(path)
        say("Data file not found: #{path}", :red)
        exit 1
      end

      parse_build_data_file(path)
    end

    def parse_build_data_file(path)
      content = File.read(path)
      if File.extname(path) == ".json"
        require "json"
        return JSON.parse(content)
      end

      require "yaml"
      YAML.safe_load(content) || {}
    end

    def apply_metadata_updates(core_properties)
      updated = false
      METADATA_SETTERS.each do |opt, setter|
        next unless options[opt]

        setter.call(core_properties, options[opt]) if core_properties
        updated = true
      end
      updated
    end

    def display_metadata(core_properties)
      meta = metadata_hash(core_properties)
      if options[:json]
        require "json"
        puts JSON.pretty_generate(meta)
      else
        display_metadata_table(meta)
      end
    end

    def metadata_hash(props)
      {
        title: props&.title, author: props&.creator,
        subject: props&.subject, keywords: props&.keywords,
        description: props&.description, last_modified_by: props&.last_modified_by,
        revision: props&.revision, created: props&.created,
        modified: props&.modified
      }
    end

    def display_metadata_table(meta)
      say "Document Metadata:", :cyan
      METADATA_FIELDS.each do |label, key, blank|
        say "  #{label.ljust(12)} #{meta[key] || blank}"
      end
    end
  end
end
