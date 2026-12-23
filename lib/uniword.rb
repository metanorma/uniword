# frozen_string_literal: true

# Prime the Moxml adapter selection BEFORE lutaml-model loads it, so the
# default is resolved deterministically from a clean load state. moxml
# memoizes its first verdict: Leptris when the engine's capability probe
# passes, otherwise the first loaded XML library (Nokogiri > Ox > Oga).
# When another gem in the bundle loads Ox early (e.g. Plurimath's chain
# on Ruby 4.0, where the Leptris probe legitimately fails per
# leptris-ruby#1966), an unpinned process silently runs the whole OOXML
# stack under the deprecated Ox adapter, whose serialization semantics
# differ (XSD round-trip attribute losses). Requiring our gemspec
# runtime dependency here freezes: Leptris when usable, else moxml's
# Nokogiri fallback - the contract documented below and validated in CI.
require "leptris"
require "lutaml/model"
require "zip"

# XML hydration, XSD validation, and HTML parsing all route through
# lutaml-model's Moxml layer with the runtime default adapter
# (Leptris). Nokogiri remains available as an alternative Moxml
# adapter for development and testing.

# Uniword is a comprehensive Ruby library for reading and writing Microsoft Word
# documents in DOCX format using a schema-driven architecture.
#
# Version 2.0 uses generated classes from YAML schemas covering 760 elements
# across 22 OOXML namespaces with perfect round-trip fidelity.
#
# @example Create a simple document (Builder API)
#   doc = Uniword::Builder::DocumentBuilder.new
#   doc.paragraph { |p| p << "Hello World" }
#   doc.save('output.docx')
#
# @example Create a simple document (model API)
#   doc = Uniword::Wordprocessingml::DocumentRoot.new
#   doc.body.paragraphs << Uniword::Wordprocessingml::Paragraph.new(
#     runs: [Uniword::Wordprocessingml::Run.new(text: "Hello World")]
#   )
#   doc.save('output.docx')
#
# @example Read an existing document
#   doc = Uniword::DocumentFactory.from_file('input.docx')
#   puts doc.text
#   doc.paragraphs.each { |p| puts p.text }
#
# @example Apply theme and StyleSet
#   doc = Uniword::Builder::DocumentBuilder.new
#   doc.paragraph { |p| p << "Hello World" }
#   doc.apply_theme('celestial')
#   doc.apply_styleset('signature')
#   doc.save('output.docx')
#
# @see DocumentFactory Factory for reading documents
module Uniword
  # The adapter boot resolved (leptris when usable, else moxml's
  # nokogiri fallback). Gems loaded after uniword can overwrite lutaml's
  # process-global adapter at their own require or first-parse time -
  # plurimath's mml chain writes
  # Lutaml::Model::Config.xml_adapter_type = :ox (plurimath#588) - so
  # every public entry point pins this value for the duration of its
  # operation via with_boot_adapter.
  UNIWORD_XML_ADAPTER = Moxml::Config.default_adapter

  # Pin the adapter boot resolved for the duration of a uniword
  # operation and restore the caller's value on return. lutaml's adapter
  # setting is process-global: a foreign gem's write (plurimath#588's
  # :ox) must not change uniword's serialization or validation
  # semantics mid-operation - and uniword's entries must not clobber
  # the host's value for the rest of the process. A host may have
  # configured the adapter for its own serializations (metanorma pins
  # :nokogiri for its collection Config; a bare re-assert turned that
  # lane onto the leptris adapter and reformatted its inline XML -
  # metanorma's collection.doc Word suite). nil means the unset
  # delegate form (which resolves to the same Moxml default) and is
  # restored as-is.
  def self.with_boot_adapter
    prior = Lutaml::Model::Config.xml_adapter_type
    Lutaml::Model::Config.xml_adapter_type = UNIWORD_XML_ADAPTER
    yield
  ensure
    Lutaml::Model::Config.xml_adapter_type = prior
  end

  # Re-assert the adapter boot resolved when another gem's global write
  # has replaced it. nil means the unset delegate form (which resolves to
  # the same Moxml default) and is left alone; a concrete foreign value
  # is replaced. Kept for 1.7.10 API compatibility: the entry points no
  # longer call this - they scope the pin with with_boot_adapter,
  # because a bare re-assert permanently overwrites a host-configured
  # adapter for the rest of the process.
  def self.ensure_adapter!
    current = Lutaml::Model::Config.xml_adapter_type
    return if current.nil? || current == UNIWORD_XML_ADAPTER

    Lutaml::Model::Config.xml_adapter_type = UNIWORD_XML_ADAPTER
  end

  # Wire Uniword into Omml's context system so Omml::Models types resolve
  # correctly when used as attribute types on Uniword's serializable classes
  # (Paragraph#o_maths typed as Omml::Models::CTOMath, etc.).
  # register_in creates a :uniword context with all Omml models registered
  # directly, falling back to :default for Uniword's own types. Setting
  # Config.default_register means from_xml/to_xml calls without an explicit
  # register: argument use :uniword automatically.
  #
  # OmmlIntegration (autoloaded below) then substitutes omml's minimal
  # WordprocessingML stubs with Uniword's richer classes via the Register's
  # type substitution mechanism — single source of truth for WordprocessingML.
  require "omml"
  Omml::Configuration.register_in(:uniword)
  Lutaml::Model::Config.default_register = :uniword

  autoload :OmmlIntegration, "uniword/omml_integration"

  # Version constant
  autoload :VERSION, "uniword/version"
  autoload :ModelAttributeAccess, "uniword/model_attribute_access"

  # === Namespace Modules (autoload) ===
  # All autoloads MUST be inside the module they're registering constants for

  # OOXML module with Namespaces autoload chain
  autoload :Ooxml, "uniword/ooxml"

  # DOCX file format namespace
  autoload :Docx, "uniword/docx"

  # Properties module
  autoload :Properties, "uniword/properties"

  # XML namespace modules
  autoload :Wordprocessingml, "uniword/wordprocessingml"
  autoload :WpDrawing, "uniword/wp_drawing"
  autoload :Drawingml, "uniword/drawingml"
  autoload :Vml, "uniword/vml"
  autoload :VmlWord, "uniword/vml_word"
  autoload :WordprocessingShape, "uniword/wordprocessing_shape"
  autoload :WordprocessingGroup, "uniword/wordprocessing_group"
  autoload :Math, "uniword/math"
  autoload :SharedTypes, "uniword/shared_types"

  # === Infrastructure Classes (autoload) ===
  autoload :DocumentFactory, "uniword/document_factory"
  autoload :DocumentWriter, "uniword/document_writer"
  autoload :ThemeWriter, "uniword/theme_writer"
  autoload :FormatDetector, "uniword/format_detector"

  # Error classes
  autoload :Error, "uniword/errors"
  autoload :FileNotFoundError, "uniword/errors"
  autoload :InvalidFormatError, "uniword/errors"
  autoload :CorruptedFileError, "uniword/errors"
  autoload :ValidationError, "uniword/errors"
  autoload :ReadOnlyError, "uniword/errors"
  autoload :DependencyError, "uniword/errors"
  autoload :UnsupportedOperationError, "uniword/errors"
  autoload :ConversionError, "uniword/errors"
  autoload :MissingVariablesError, "uniword/errors"
  autoload :FidelityError, "uniword/errors"

  # Styles (moved to wordprocessingml/styles/)
  autoload :Styles, "uniword/wordprocessingml/styles"

  # Namespace autoloads (autoloads done in immediate parent namespace files)
  autoload :Template, "uniword/template"
  autoload :TemplateManager, "uniword/template_manager"
  autoload :Visitor, "uniword/visitor"
  autoload :Stylesets, "uniword/stylesets"
  autoload :Infrastructure, "uniword/infrastructure"
  autoload :Accessibility, "uniword/accessibility"
  autoload :Assembly, "uniword/assembly"
  autoload :Batch, "uniword/batch"
  autoload :Quality, "uniword/quality"
  autoload :Schema, "uniword/schema"

  # Namespace autoloads (Phase 2 of autoload migration)
  autoload :Configuration, "uniword/configuration"
  autoload :Context, "uniword/context"
  autoload :Transformation, "uniword/transformation"
  autoload :Validation, "uniword/validation"
  autoload :Mhtml, "uniword/mhtml"
  autoload :Themes, "uniword/themes"
  autoload :Resource, "uniword/resource"
  autoload :Images, "uniword/images"
  autoload :Toc, "uniword/toc"

  # Stylesets and numbering (moved to wordprocessingml/)
  autoload :StyleSet, "uniword/styleset"

  # Content types and document properties
  autoload :ContentTypes, "uniword/content_types"
  autoload :Glossary, "uniword/glossary"
  autoload :HtmlImporter, "uniword/html_importer"

  # Builder API (construction layer for OOXML models)
  autoload :Builder, "uniword/builder"

  # Find & replace over document parts (body, headers, footers,
  # footnotes, endnotes, comments, styles).
  autoload :FindReplace, "uniword/find_replace"

  # Document redaction (PII patterns, custom regex).
  autoload :Redact, "uniword/redact"

  # Document lint (style-guide enforcement).
  autoload :Lint, "uniword/lint"

  # Auto-numbered captions + cross-references.
  autoload :Caption, "uniword/caption"

  # Plugin system (validators, transformers, CLI commands).
  autoload :Plugin, "uniword/plugin"

  # Plain-text (Markdown / AsciiDoc) conversion via Ceradoc. The
  # ceradoc gems are optional at runtime and lazily required.
  autoload :Converter, "uniword/converter"

  # CLI
  module Cli
    autoload :Completions, "uniword/cli/completions"
    autoload :HelpSwitch, "uniword/cli/help_switch"
    autoload :NoColor, "uniword/cli/no_color"
    autoload :PlainTextCommand, "uniword/cli/plain_text_command"
  end
  autoload :CLI, "uniword/cli/main"
  autoload :GenerateCLI, "uniword/cli/generate_cli"
  autoload :FontsCLI, "uniword/cli/fonts_cli"
  autoload :PageCLI, "uniword/cli/page_cli"
  autoload :StylesCLI, "uniword/cli/styles_cli"
  autoload :DiffCLI, "uniword/cli/diff_cli"
  autoload :TemplateCLI, "uniword/cli/template_cli"
  autoload :CLIHelpers, "uniword/cli/helpers"
  autoload :StyleSetCLI, "uniword/cli/styleset_cli"
  autoload :ResourcesCLI, "uniword/cli/resources_cli"
  autoload :ThemeCLI, "uniword/cli/theme_cli"
  autoload :ReviewCLI, "uniword/cli/review_cli"
  autoload :CommentsCLI, "uniword/cli/comments_cli"
  autoload :RevisionsCLI, "uniword/cli/revisions_cli"
  autoload :TocCLI, "uniword/cli/toc_cli"
  autoload :ImagesCLI, "uniword/cli/images_cli"
  autoload :SpellcheckCLI, "uniword/cli/spellcheck_cli"
  autoload :HeadersCLI, "uniword/cli/headers_cli"
  autoload :WatermarkCLI, "uniword/cli/watermark_cli"
  autoload :ProtectCLI, "uniword/cli/protect_cli"

  # Diff (document comparison)
  autoload :Diff, "uniword/diff"

  # Review (comments and tracked changes)
  autoload :Review, "uniword/review"

  # Shared tagging modules
  autoload :HasRunPosition, "uniword/has_run_position"
  autoload :DocumentInput, "uniword/document_input"

  # Spellcheck (spell and grammar checking)
  autoload :Spellcheck, "uniword/spellcheck"

  # Generation
  autoload :Generation, "uniword/generation"

  # Headers/Footers
  autoload :HeadersFooters, "uniword/headers_footers"

  # Watermark
  autoload :Watermark, "uniword/watermark"

  # Protect
  autoload :Protect, "uniword/protect"

  # Word implementation detection
  autoload :WordImplementation, "uniword/word_implementation"
  autoload :WordImplementationFactory, "uniword/word_implementation_factory"
  autoload :WordImplementationMacos, "uniword/word_implementation_macos"
  autoload :WordImplementationWindows, "uniword/word_implementation_windows"
  autoload :WordImplementationLinux, "uniword/word_implementation_linux"
  autoload :WordImplementationNull, "uniword/word_implementation_null"

  # === Top-Level Classes (autoload) ===
  autoload :Element, "uniword/element"

  # Document structure and components
  autoload :Bibliography, "uniword/bibliography"
  autoload :Bookmark, "uniword/bookmark"
  autoload :Chart, "uniword/chart"
  autoload :Comment, "uniword/comment"
  autoload :CommentRange, "uniword/comment_range"
  autoload :CommentsPart, "uniword/comments_part"
  autoload :DocumentVariables, "uniword/document_variables"
  autoload :Endnote, "uniword/endnote"
  autoload :Field, "uniword/field"
  autoload :Footer, "uniword/footer"
  autoload :Footnote, "uniword/footnote"
  autoload :Header, "uniword/header"
  autoload :Hyperlink, "uniword/hyperlink"
  autoload :Image, "uniword/image"
  autoload :MathEquation, "uniword/math_equation"
  autoload :Picture, "uniword/picture"
  autoload :Revision, "uniword/revision"
  autoload :Section, "uniword/section"
  autoload :SectionProperties, "uniword/section_properties"
  autoload :TextBox, "uniword/text_box"
  autoload :TextFrame, "uniword/text_frame"
  autoload :TrackedChanges, "uniword/tracked_changes"

  # Table components
  autoload :TableBorder, "uniword/table_border"

  # Formatting and styling
  autoload :ColumnConfiguration, "uniword/column_configuration"
  autoload :LineNumbering, "uniword/line_numbering"
  autoload :PageBorders, "uniword/page_borders"
  autoload :ParagraphBorder, "uniword/paragraph_border"
  autoload :ParagraphBorders, "uniword/paragraph_border"
  autoload :ParagraphBorderSide, "uniword/paragraph_border"
  autoload :Shading, "uniword/shading"
  autoload :TabStop, "uniword/tab_stop"

  # Infrastructure and utilities
  autoload :Customxml, "uniword/customxml"
  autoload :ElementRegistry, "uniword/element_registry"
  autoload :FormatConverter, "uniword/format_converter"
  autoload :LazyLoader, "uniword/lazy_loader"
  autoload :Serialization, "uniword/serialization/ooxml_serializer"
  autoload :Logger, "uniword/logger"
  autoload :Loggable, "uniword/loggable"
  autoload :StreamingParser, "uniword/streaming_parser"

  # Additional namespace loaders (Office ML variants)
  autoload :Office, "uniword/office"
  autoload :Presentationml, "uniword/presentationml"
  autoload :Spreadsheetml, "uniword/spreadsheetml"
  autoload :VmlOffice, "uniword/vml_office"
  autoload :Wordprocessingml2010, "uniword/wordprocessingml_2010"
  autoload :Wordprocessingml2013, "uniword/wordprocessingml_2013"
  autoload :Wordprocessingml2016, "uniword/wordprocessingml_2016"

  # Module-level convenience methods
  class << self
    # Create a new document
    #
    # @return [Wordprocessingml::DocumentRoot] New document instance
    def new
      Wordprocessingml::DocumentRoot.new
    end

    # The runtime configuration of the calling Ractor's Context (see
    # Uniword::Context): the main Ractor's by default, a worker's own
    # when the caller created the worker's Context.
    #
    # @return [Configuration] The configuration instance
    #
    # @example
    #   Uniword.configuration.validate_on_save # => true
    def configuration
      Context.current.configuration
    end

    # Configure the runtime policy of the calling Ractor's Context.
    #
    # @yieldparam config [Configuration] The configuration instance
    # @return [Configuration] The configuration instance
    #
    # @example
    #   Uniword.configure do |config|
    #     config.xsd_validation = true
    #   end
    def configure
      yield(configuration)
      configuration
    end

    # Load document from file
    #
    # @param path [String] File path
    # @return [Document] Loaded document
    def load(path)
      DocumentFactory.from_file(path)
    end

    # Read document from file (alias for load)
    #
    # @param path [String] File path
    # @return [Document] Loaded document
    def read(path)
      load(path)
    end

    # Parse document from string
    #
    # @param data [String] DOCX binary data
    # @return [Document] Parsed document
    def parse(data)
      DocumentFactory.from_file_data(data)
    end

    # Detect format of file
    #
    # @param path [String] File path
    # @return [Symbol] Format (:docx, :dotx, etc.)
    def detect_format(path)
      FormatDetector.detect(path)
    end

    # Get the logger instance
    #
    # @return [::Logger] The logger instance
    def logger
      Logger.logger
    end

    # Set a custom logger
    #
    # @param custom_logger [::Logger] Custom logger instance
    # @return [::Logger] The logger that was set
    def logger=(custom_logger)
      Logger.logger = custom_logger
    end

    # Check if debug logging is enabled
    #
    # @return [Boolean] true if debug level is set
    def debug?
      logger.level == ::Logger::DEBUG
    end

    # Enable debug level logging
    #
    # @return [void]
    def enable_debug_logging
      logger.level = ::Logger::DEBUG
    end

    # Disable debug level logging (set to WARN)
    #
    # @return [void]
    def disable_debug_logging
      logger.level = ::Logger::WARN
    end

    # Convert HTML to a document with paragraphs
    #
    # @param html [String] HTML content
    # @return [Uniword::Wordprocessingml::DocumentRoot] Document with paragraphs
    def from_html(html)
      doc = Wordprocessingml::DocumentRoot.new
      paragraphs = HtmlImporter.import(html)
      paragraphs.each do |para|
        doc.body.paragraphs << para
      end
      doc
    end

    # Convert HTML directly to a DOCX file
    #
    # @param html [String] HTML content
    # @param path [String] Output path for DOCX file
    # @return [void]
    def html_to_docx(html, path)
      from_html(html).to_file(path)
    end
  end

  # Register WordprocessingML substitutions after autoloads are declared
  # so OmmlIntegration can resolve Uniword class constants via const_get.
  OmmlIntegration.register
end
