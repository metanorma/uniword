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
        @model.page_margins ||= Wordprocessingml::PageMargins.new
        @model.page_margins.top = top
        @model.page_margins.bottom = bottom
        @model.page_margins.left = left
        @model.page_margins.right = right
        @model.page_margins.header = header
        @model.page_margins.footer = footer
        @model.page_margins.gutter = gutter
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

      def add_header_footer(kind, type, ref_class)
        allocator = @document&.allocator
        builder = HeaderFooterBuilder.new(kind, type: type, allocator: allocator)
        yield builder if block_given?

        refs = @model.public_send("#{kind}_references")
        ref = refs.find { |item| item.type == type }
        r_id = if @document
                 register_part(kind, type, builder.build, ref)
               else
                 prefix = kind == :header ? "Hdr" : "Ftr"
                 "rId#{prefix}#{type}"
               end
        refs.delete(ref) if ref
        refs << ref_class.new(type: type, r_id: r_id)
        @model.element_order = nil
        @model.title_pg ||= Wordprocessingml::TitlePg.new if type == "first"
        enable_even_headers if @document && type == "even"
        (@header_builders ||= {})[type] = builder if kind == :header
        (@footer_builders ||= {})[type] = builder if kind == :footer
        builder
      end

      def register_part(kind, type, content, ref)
        parts = @document.header_footer_parts
        existing = parts.find do |part|
          ref && part.kind == kind && !part.loaded? && part.r_id == ref.r_id
        end
        existing ||= pending_final_part(parts, kind, type)
        if existing
          existing.content = content
          return existing.r_id ||= alloc_part_rid(kind, existing.target)
        end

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
