# frozen_string_literal: true

module Uniword
  module Transformation
    # Transformer for converting between format-specific model representations.
    #
    # Responsibility: Transform Document models from one format's conventions
    # to another format's conventions. Single Responsibility - transformation only.
    #
    # The same Uniword model classes (Document, Paragraph, Run, Table) are used
    # for both DOCX and MHTML, but their properties and structure may differ based
    # on format conventions. The Transformer explicitly converts between these
    # conventions using declarative transformation rules.
    #
    # Architecture:
    # - Uses TransformationRuleRegistry (Open/Closed Principle)
    # - Delegates to specific rules for each element type (Single Responsibility)
    # - Rules are MECE (Mutually Exclusive, Collectively Exhaustive)
    # - Clean separation from serialization/deserialization
    #
    # @example Transform DOCX model to MHTML model
    #   transformer = Uniword::Transformation::Transformer.new
    #   mhtml_document = transformer.transform(
    #     source: docx_document,
    #     source_format: :docx,
    #     target_format: :mhtml
    #   )
    #
    # @example Named transformation methods
    #   mhtml_doc = transformer.docx_to_mhtml(docx_doc)
    #   docx_doc = transformer.mhtml_to_docx(mhtml_doc)
    class Transformer
      VALID_FORMATS = %i[docx docm dotx dotm mhtml].freeze

      # Rule classes registered for both directions of every format pair.
      DEFAULT_RULE_CLASSES = [
        ParagraphTransformationRule,
        RunTransformationRule,
        TableTransformationRule,
        ImageTransformationRule,
        HyperlinkTransformationRule,
      ].freeze

      FORMAT_PAIRS = [%i[docx mhtml], %i[mhtml docx]].freeze
      Ractor.make_shareable(FORMAT_PAIRS)

      # Initialize transformer with transformation rules
      def initialize
        @rule_registry = TransformationRuleRegistry.new
        register_default_rules
      end

      # Transform a document from one format to another
      #
      # Explicitly declares source and target formats - no automatic detection.
      #
      # @param source [Wordprocessingml::DocumentRoot] Source document model
      # @param source_format [Symbol] Source format (:docx or :mhtml)
      # @param target_format [Symbol] Target format (:docx or :mhtml)
      # @return [Wordprocessingml::DocumentRoot] Transformed document model
      # @raise [ArgumentError] if parameters are invalid
      #
      # @example Explicit transformation
      #   target_doc = transformer.transform(
      #     source: source_doc,
      #     source_format: :docx,
      #     target_format: :mhtml
      #   )
      def transform(source:, source_format:, target_format:)
        validate_transformation(source, source_format, target_format)
        return transform_to_mhtml(source) if target_format == :mhtml
        return transform_from_mhtml(source) if source_format == :mhtml

        transform_to_target(source, source_format, target_format)
      end

      def transform_to_target(source, source_format, target_format)
        target = Wordprocessingml::DocumentRoot.new
        transform_metadata(source, target, source_format, target_format)
        transform_body_elements(source, target, source_format, target_format)
        target
      end

      # Transform DOCX model to MHTML model
      #
      # Explicitly named method - clear intent, no magic.
      #
      # @param docx_document [Document] DOCX document model
      # @return [Document] MHTML document model
      #
      # @example Transform DOCX to MHTML
      #   mhtml_doc = transformer.docx_to_mhtml(docx_doc)
      def docx_to_mhtml(docx_document)
        transform(
          source: docx_document,
          source_format: :docx,
          target_format: :mhtml,
        )
      end

      # Transform DOCX Package to MHTML model (preserves correct core_properties)
      #
      # Use this when you have a DocxPackage to ensure core_properties are preserved.
      #
      # @param docx_package [Uniword::Docx::Package] DOCX package with document and core_properties
      # @param document_name [String] Optional document name for Content-Location
      #   (e.g., 'blank' for blank.docx). If not provided, extracts from relationships.
      # @return [Uniword::Mhtml::Document] MHTML document model
      #
      # @example Transform DOCX Package to MHTML
      #   mhtml_doc = transformer.docx_package_to_mhtml(docx_pkg, 'blank')
      def docx_package_to_mhtml(docx_package, document_name = nil)
        # Prefer document_rels (contains hyperlinks) over package_rels
        rels = docx_package.document_rels || docx_package.package_rels
        OoxmlToMhtmlConverter.document_to_mht(
          docx_package.document,
          docx_package.core_properties,
          rels,
          document_name,
        )
      end

      # Transform MHTML model to DOCX model
      #
      # Explicitly named method - clear intent, no magic.
      #
      # @param mhtml_document [Document] MHTML document model
      # @return [Document] DOCX document model
      #
      # @example Transform MHTML to DOCX
      #   docx_doc = transformer.mhtml_to_docx(mhtml_doc)
      def mhtml_to_docx(mhtml_document)
        transform(
          source: mhtml_document,
          source_format: :mhtml,
          target_format: :docx,
        )
      end

      # Register a custom transformation rule
      #
      # Allows extension without modification (Open/Closed Principle)
      #
      # @param rule [TransformationRule] The rule to register
      # @return [self] Returns self for method chaining
      #
      # @example Register custom rule
      #   transformer.register_rule(CustomTransformationRule.new(
      #     source_format: :docx,
      #     target_format: :mhtml
      #   ))
      def register_rule(rule)
        @rule_registry.register(rule)
        self
      end

      private

      # Transform OOXML document to MHTML document
      #
      # @param source [Uniword::Wordprocessingml::DocumentRoot] OOXML source document
      # @return [Uniword::Mhtml::Document] MHTML document with HTML content
      def transform_to_mhtml(source)
        # Use the OoxmlToMhtmlConverter for full-fidelity MHT output
        OoxmlToMhtmlConverter.document_to_mht(source)
      end

      # Transform MHTML document to OOXML document
      #
      # @param source [Uniword::Mhtml::Document] MHTML source document
      # @return [Uniword::Wordprocessingml::DocumentRoot] OOXML document
      def transform_from_mhtml(source)
        ooxml_doc = Wordprocessingml::DocumentRoot.new
        html_content = mhtml_html_content(source)
        return ooxml_doc if html_content.nil? || html_content.empty?

        append_html_content(ooxml_doc, html_content)
        apply_mhtml_metadata(ooxml_doc, source.document_properties)
        ooxml_doc
      end

      def mhtml_html_content(source)
        source.raw_html if source.is_a?(Uniword::Mhtml::Document) && source.raw_html
      end

      def append_html_content(ooxml_doc, html_content)
        ooxml_doc.body.paragraphs.concat(
          HtmlToOoxmlConverter.html_to_paragraphs(html_content),
        )
        HtmlToOoxmlConverter.html_to_tables(html_content).each do |table|
          ooxml_doc.body.tables << table
        end
      end

      def apply_mhtml_metadata(ooxml_doc, doc_props)
        return unless doc_props

        ooxml_doc.core_properties ||= Uniword::Ooxml::CoreProperties.new
        props = ooxml_doc.core_properties
        apply_author_metadata(props, doc_props)
        apply_date_metadata(props, doc_props)
      end

      def apply_author_metadata(props, doc_props)
        props.creator = doc_props.author if doc_props.author
        props.last_modified_by = doc_props.last_author if doc_props.last_author
      end

      def apply_date_metadata(props, doc_props)
        props.created = dcterms_created(doc_props.created) if doc_props.created
        props.modified = dcterms_modified(doc_props.last_saved) if doc_props.last_saved
      end

      def dcterms_created(value)
        Uniword::Ooxml::Types::DctermsCreatedType.new(
          value: value, type: "dcterms:W3CDTF",
        )
      end

      def dcterms_modified(value)
        Uniword::Ooxml::Types::DctermsModifiedType.new(
          value: value, type: "dcterms:W3CDTF",
        )
      end

      # Transform body elements (paragraphs and tables)
      #
      # @param source [Document] Source document
      # @param target [Document] Target document
      # @param source_format [Symbol] Source format
      # @param target_format [Symbol] Target format
      def transform_body_elements(source, target, source_format, target_format)
        source.body.elements.each do |element|
          transformed = transform_element(
            element: element,
            source_format: source_format,
            target_format: target_format,
          )
          append_transformed_elements(target, transformed)
        end
      end

      def append_transformed_elements(target, transformed)
        Array(transformed).each do |element|
          case element
          when Wordprocessingml::Paragraph
            target.body.paragraphs << element
          when Wordprocessingml::Table
            target.body.tables << element
          end
        end
      end

      # Transform a single element
      #
      # Finds appropriate transformation rule and applies it.
      #
      # @param element [Element] Source element
      # @param source_format [Symbol] Source format
      # @param target_format [Symbol] Target format
      # @return [Element, Array<Element>] Transformed element(s)
      def transform_element(element:, source_format:, target_format:)
        # Find applicable transformation rule
        rule = @rule_registry.find_rule(
          element_type: element.class,
          source_format: source_format,
          target_format: target_format,
        )

        # Apply transformation
        rule.transform(element)
      end

      # Transform document-level metadata
      #
      # Copies styles, theme, numbering configuration with format adaptation
      #
      # @param source [Document] Source document
      # @param target [Document] Target document
      # @param source_format [Symbol] Source format
      # @param target_format [Symbol] Target format
      def transform_metadata(source, target, _source_format, target_format)
        copy_style_metadata(source, target)
        target.theme = source.theme.dup if source.theme && target_format == :docx
        target.sections = source.sections.map(&:dup) if source.sections
        target.bookmarks = source.bookmarks.dup if source.bookmarks
      end

      def copy_style_metadata(source, target)
        target.styles_configuration = source.styles_configuration.dup if source.styles_configuration
        target.numbering_configuration = source.numbering_configuration.dup if source.numbering_configuration
      end

      # Register default transformation rules
      #
      # Creates rules for all standard element types
      def register_default_rules
        DEFAULT_RULE_CLASSES.each { |klass| register_rule_class(klass) }
      end

      def register_rule_class(klass)
        FORMAT_PAIRS.each do |source_format, target_format|
          @rule_registry.register(
            klass.new(source_format: source_format, target_format: target_format),
          )
        end
      end

      # Validate transformation parameters
      #
      # @param source [Object] Source object to validate
      # @param source_format [Symbol] Source format
      # @param target_format [Symbol] Target format
      # @raise [ArgumentError] if parameters are invalid
      def validate_transformation(source, source_format, target_format)
        unless source.is_a?(Wordprocessingml::DocumentRoot) || source.is_a?(Uniword::Mhtml::Document)
          raise ArgumentError, "Source must be a Document or Mhtml::Document"
        end

        validate_format(source_format, "Source")
        validate_format(target_format, "Target")
      end

      def validate_format(format, label)
        return if VALID_FORMATS.include?(format)

        raise ArgumentError,
              "#{label} format must be :docx, :docm, :dotx, :dotm or :mhtml, got #{format.inspect}"
      end
    end
  end
end
