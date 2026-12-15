# frozen_string_literal: true

module Uniword
  module Builder
    # Builds and configures SectionProperties objects.
    #
    # @example Configure page setup
    #   doc.section do |s|
    #     s.page_size(width: 12240, height: 15840)
    #     s.margins(top: 1440, bottom: 1440, left: 1440, right: 1440)
    #   end
    #
    # @example Configure section with page numbering
    #   doc.section(type: 'nextPage') do |s|
    #     s.page_size(orientation: 'landscape')
    #     s.page_numbering(start: 1, format: 'lowerRoman')
    #     s.margins(top: 720, bottom: 720)
    #   end
    class SectionBuilder < BaseBuilder
      def self.default_model_class
        Wordprocessingml::SectionProperties
      end

      # @param document [DocumentRoot, nil] registers header/footer
      #   parts in this document when given
      # @param final [Boolean] true for the document's final section,
      #   which takes over document-level headers/footers of a type
      def initialize(model = nil, document: nil, final: false)
        super(model)
        @document = document
        @final = final
        ensure_section_defaults
      end

      def type=(value)
        @model.type = value && Wordprocessingml::SectionType.new(value: value)
        @model.element_order = nil
        self
      end

      def page_size(width: Wordprocessingml::PageDefaults::LETTER_WIDTH,
                     height: Wordprocessingml::PageDefaults::LETTER_HEIGHT,
                     orientation: "portrait")
        @model.page_size ||= Wordprocessingml::PageSize.new
        @model.page_size.width = width
        @model.page_size.height = height
        @model.page_size.orientation = orientation
        self
      end

      def margins(top: 1440, bottom: 1440, left: 1440, right: 1440,
                  header: 720, footer: 720, gutter: 0)
        m = @model.page_margins ||= Wordprocessingml::PageMargins.new
        m.top = top
        m.bottom = bottom
        m.left = left
        m.right = right
        m.header = header
        m.footer = footer
        m.gutter = gutter
        self
      end

      def page_numbering(start: nil, format: nil)
        @model.page_numbering ||= Wordprocessingml::PageNumbering.new
        @model.page_numbering.start = start if start
        @model.page_numbering.format = format if format
        self
      end

      def columns(count: 1, spacing: 720)
        @model.columns ||= Wordprocessingml::Columns.new
        @model.columns.num = count
        @model.columns.space = spacing
        self
      end

      def header(type: "default", &block)
        add_header_footer(:header, type.to_s, Wordprocessingml::HeaderReference, &block)
      end

      def footer(type: "default", &block)
        add_header_footer(:footer, type.to_s, Wordprocessingml::FooterReference, &block)
      end

      # Built header content models keyed by type.
      def header_models
        (@header_builders || {}).transform_values(&:build)
      end

      # Built footer content models keyed by type.
      def footer_models
        (@footer_builders || {}).transform_values(&:build)
      end

      private

      def add_header_footer(kind, type, ref_class, &block)
        builder = build_header_footer(kind, type, &block)
        refs = header_footer_references(kind)
        ref = refs.find { |item| item.type == type }
        r_id = resolve_header_footer_rid(kind, type, builder, ref)
        replace_reference(refs, ref, ref_class.new(type: type, r_id: r_id))
        finalize_header_footer(kind, type, builder)
        builder
      end

      def build_header_footer(kind, type)
        allocator = @document&.allocator
        builder = HeaderFooterBuilder.new(kind, type: type, allocator: allocator)
        yield builder if block_given?
        builder
      end

      def header_footer_references(kind)
        kind == :header ? @model.header_references : @model.footer_references
      end

      def resolve_header_footer_rid(kind, type, builder, ref)
        if @document
          register_part(kind, type, builder.build, ref)
        else
          prefix = kind == :header ? "Hdr" : "Ftr"
          "rId#{prefix}#{type}"
        end
      end

      def replace_reference(refs, ref, new_ref)
        refs.delete(ref) if ref
        refs << new_ref
      end

      def finalize_header_footer(kind, type, builder)
        @model.element_order = nil
        apply_first_page_settings(type)
        record_header_footer_builder(kind, type, builder)
      end

      def apply_first_page_settings(type)
        @model.title_pg ||= Wordprocessingml::TitlePg.new if type == "first"
        enable_even_headers if @document && type == "even"
      end

      def record_header_footer_builder(kind, type, builder)
        (@header_builders ||= {})[type] = builder if kind == :header
        (@footer_builders ||= {})[type] = builder if kind == :footer
      end

      def register_part(kind, type, content, ref)
        parts = @document.header_footer_parts
        existing = find_existing_part(parts, kind, type, ref)
        return claim_existing_part(existing, kind, content) if existing

        create_header_footer_part(parts, kind, type, content)
      end

      def find_existing_part(parts, kind, type, ref)
        parts.find do |part|
          ref && part.kind == kind && !part.loaded? && part.r_id == ref.r_id
        end || pending_final_part(parts, kind, type)
      end

      def claim_existing_part(part, kind, content)
        part.content = content
        part.r_id ||= alloc_part_rid(kind, part.target)
      end

      def create_header_footer_part(parts, kind, type, content)
        target = parts.next_target(kind)
        r_id = alloc_part_rid(kind, target)
        parts << Docx::HeaderFooterPart.new(kind: kind, type: type,
                                            content: content, target: target,
                                            r_id: r_id)
        r_id
      end

      # A part added by DocumentBuilder#header/#footer for the final
      # section; it has no relationship until a section claims it.
      def pending_final_part(parts, kind, type)
        return unless @final

        parts.find do |part|
          part.kind == kind && part.type == type && !part.loaded? &&
            part.r_id.nil?
        end
      end

      def alloc_part_rid(kind, target)
        rel_type = Ooxml::PartRegistry.find_by_key(kind).rel_type
        @document.allocator.alloc_rid(target: target, type: rel_type)
      end

      def enable_even_headers
        settings = @document.settings ||= Wordprocessingml::Settings.new
        settings.even_and_odd_headers ||= Wordprocessingml::EvenAndOddHeaders.new
      end

      def ensure_section_defaults
        page_size
        margins
        columns
        @model.doc_grid ||= Wordprocessingml::PageDefaults.default_doc_grid
      end
    end
  end
end
