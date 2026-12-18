# frozen_string_literal: true

require "set"

module Uniword
  module Builder
    # Builds and configures DocumentRoot objects.
    #
    # Top-level builder for creating Word documents.
    #
    # @example Create a new document
    #   doc = DocumentBuilder.new
    #   doc.paragraph { |p| p << 'Hello World' }
    #   doc.heading('Title', level: 1)
    #   doc.save('output.docx')
    #
    # @example Load and modify a document
    #   doc = DocumentBuilder.from_file('template.docx')
    #   doc.paragraph { |p| p << 'New content' }
    #   doc.save('modified.docx')
    #
    # @example Complete document
    #   doc = DocumentBuilder.new
    #   doc.title('Report').author('Author')
    #   doc.theme('atlas')
    #   doc.toc
    #   doc.heading('Introduction', level: 1)
    #   doc.paragraph { |p| p << 'Content...' }
    #   doc.bullet_list { |l| l.item('First'); l.item('Second') }
    #   doc.page_break
    #   doc.footer { |f| f << Builder.page_number_field }
    #   doc.save('report.docx')
    class DocumentBuilder < BaseBuilder
      attr_reader :allocator

      def self.default_model_class
        Wordprocessingml::DocumentRoot
      end

      # Every DocumentBuilder carries an IdAllocator — the single ID
      # authority — so build-time allocations (images, hyperlinks,
      # paragraph ids) and the save path draw from one registry.
      # Reuses an explicit allocator or one already on the model;
      # otherwise populates one seeded from the model's current
      # relationships (loaded documents keep their rIds; fresh models
      # start empty).
      def initialize(model = nil, allocator: nil)
        super(model)
        @allocator = allocator || @model.allocator ||
          Docx::IdAllocator.populate_from_package(@model)
        @model.allocator = @allocator
        @footnote_builder = FootnoteBuilder.new(self, allocator: @allocator)
      end

      # Load a document from file for manipulation
      #
      # @param path [String] Path to .docx file
      # @return [DocumentBuilder]
      def self.from_file(path)
        new(Uniword.load(path))
      end

      # Load a DOCX as a template, reset its body to a clean state, and
      # seed the IdAllocator from the template's existing relationships.
      #
      # Use this when you want the template's OOXML scaffolding (settings,
      # fonts, styles, theme, content_types, namespace declarations) but
      # will replace the document body with new content. This is the
      # recommended path to producing Word-valid output: starting from a
      # known-good DOCX preserves mc:Ignorable prefixes, rsid values, and
      # other structural guarantees that Word expects.
      #
      # Resets performed:
      # - Body content cleared (paragraphs, tables, SDTs, bookmarks,
      #   element_order, section_properties)
      # - User footnotes/endnotes cleared (separator/continuation kept)
      # - custom_properties and custom_xml_items cleared
      # - Stale image and customXml relationships removed
      # - IdAllocator seeded from document_rels and package_rels
      #
      # @param path [String] Path to .docx template file
      # @return [DocumentBuilder]
      # @raise [ArgumentError] if path does not exist
      def self.from_template(path)
        raise ArgumentError, "Template not found: #{path}" unless File.exist?(path)

        root = Uniword.load(path)
        reset_template_body(root)
        clear_user_notes(root)
        root.custom_properties = nil
        root.custom_xml_items = nil
        remove_stale_relationships(root)
        seed_allocator(root)
        new(root, allocator: root.allocator)
      end

      def self.reset_template_body(root)
        return unless root.body

        clear_body_content(root.body)
        root.body.section_properties = nil
      end

      def self.clear_body_content(body)
        body.paragraphs.clear
        body.tables.clear
        body.structured_document_tags.clear
        body.bookmark_starts.clear
        body.bookmark_ends.clear
        body.element_order = [] if body.element_order
      end
      private_class_method :reset_template_body

      def self.clear_user_notes(root)
        clear_user_note_entries(root.footnotes, :footnote) if root.footnotes
        clear_user_note_entries(root.endnotes, :endnote) if root.endnotes
      end
      private_class_method :clear_user_notes

      def self.clear_user_note_entries(notes, kind)
        entries = kind == :footnote ? notes.footnote_entries : notes.endnote_entries
        entries.reject! { |e| e.type != "separator" && e.type != "continuationSeparator" }
        notes.element_order = [] if notes.element_order
      end
      private_class_method :clear_user_note_entries

      def self.remove_stale_relationships(root)
        remove_rels_by_type_fragment(root.document_rels, "/image")
        remove_rels_by_type_fragment(root.document_rels, "/customXml")
        remove_rels_by_type_fragment(root.package_rels, "custom-properties")
        root.content_types&.overrides&.reject! do |o|
          part = o.part_name.to_s
          part == "/docProps/custom.xml" || part.include?("customXml/")
        end
        root.image_parts = nil
      end
      private_class_method :remove_stale_relationships

      def self.remove_rels_by_type_fragment(rels, fragment)
        return unless rels&.relationships

        rels.relationships.reject! { |r| r.type.to_s.include?(fragment) }
      end
      private_class_method :remove_rels_by_type_fragment

      def self.seed_allocator(root)
        root.allocator = Docx::IdAllocator.populate_from_package(root)
      end
      private_class_method :seed_allocator

      # Append a top-level element (paragraph or table)
      #
      # @param element [Paragraph, Table, ParagraphBuilder, TableBuilder]
      # @return [self]
      def <<(element)
        target, order = body_target_for(element)
        target << prepare_body_element(element)
        @model.body.append_to_element_order(order)
        self
      end

      # Create and add a paragraph to the document
      #
      # @param text [String, nil] Optional text content
      # @yield [ParagraphBuilder] Builder for configuration
      # @return [ParagraphBuilder] The paragraph builder
      def paragraph(text = nil)
        para = ParagraphBuilder.new(allocator: @allocator)
        para << text if text
        yield(para) if block_given?
        self << para
        para
      end

      # Create and add a heading paragraph
      #
      # @param text [String] Heading text
      # @param level [Integer] Heading level (1-9, default 1)
      # @yield [ParagraphBuilder] Builder for additional configuration
      # @return [ParagraphBuilder] The paragraph builder
      def heading(text, level: 1)
        para = ParagraphBuilder.new(allocator: @allocator)
        para.style = "Heading#{level}"
        para << text
        self << para
        para
      end

      # Insert a page break
      #
      # @return [self]
      def page_break
        self << Wordprocessingml::Paragraph.new(
          runs: [Builder.page_break],
        )
        self
      end

      # Create and add a table to the document
      #
      # @yield [TableBuilder] Builder for table configuration
      # @return [TableBuilder] The table builder
      def table
        tbl = TableBuilder.new
        yield(tbl) if block_given?
        self << tbl
        tbl
      end

      # Configure section properties
      #
      # @param type [String] Section break type ('nextPage', 'continuous', 'evenPage', 'oddPage')
      # @yield [SectionBuilder] Builder for section configuration
      # @return [SectionBuilder] The section builder
      def section(type: "nextPage")
        existing = @model.body.section_properties
        sec = new_section_builder(existing, type)
        yield sec if block_given?
        apply_section(sec, existing)
        sec
      end

      # End the current section with a paragraph carrying its properties.
      # Use #section to configure the final section.
      #
      # @param type [String] Section start type
      # @yield [SectionBuilder] Builder for the section that ends here
      # @return [SectionBuilder] The section builder
      def section_break(type: "nextPage")
        sec = SectionBuilder.new(document: @model)
        sec.type = type
        yield sec if block_given?
        self << Wordprocessingml::Paragraph.new(
          properties: Wordprocessingml::ParagraphProperties.new(
            section_properties: sec.build,
          ),
        )
        sec
      end

      # Configure a header
      #
      # @param type [String] Header type ('default', 'first', 'even')
      # @yield [HeaderFooterBuilder] Builder for header content
      # @return [HeaderFooterBuilder] The header/footer builder
      def header(type: "default")
        hf = HeaderFooterBuilder.new(:header, type: type, allocator: @allocator)
        yield(hf) if block_given?
        store_final_section_part(:header, type, hf.build)
        hf
      end

      # Configure a footer
      #
      # @param type [String] Footer type ('default', 'first', 'even')
      # @yield [HeaderFooterBuilder] Builder for footer content
      # @return [HeaderFooterBuilder] The header/footer builder
      def footer(type: "default")
        hf = HeaderFooterBuilder.new(:footer, type: type, allocator: @allocator)
        yield(hf) if block_given?
        store_final_section_part(:footer, type, hf.build)
        hf
      end

      # Insert a Table of Contents
      #
      # @param title [String] TOC title (default 'Table of Contents')
      # @param styles [Array<String>, nil] Heading styles to include
      # @return [self]
      def toc(title: "Table of Contents", styles: nil)
        TocBuilder.build(title: title, styles: styles).each do |para|
          self << para
        end
        self
      end

      # Create a list (bulleted or numbered)
      #
      # @param type [Symbol] List type (:bullet, :decimal, :roman, :letter)
      # @yield [ListBuilder] Builder for list items
      # @return [ListBuilder] The list builder
      def list(type: :bullet)
        lb = ListBuilder.new(self, type: type)
        yield(lb) if block_given?
        lb
      end

      # Shorthand: create a numbered list
      #
      # @yield [ListBuilder] Builder for list items
      # @return [ListBuilder] The list builder
      def numbered_list(&block)
        list(type: :decimal, &block)
      end

      # Shorthand: create a bullet list
      #
      # @yield [ListBuilder] Builder for list items
      # @return [ListBuilder] The list builder
      def bullet_list(&block)
        list(type: :bullet, &block)
      end

      # Create a bookmark wrapping the next content
      #
      # @param name [String] Bookmark name
      # @yield [ParagraphBuilder] Builder for bookmark content
      # @return [ParagraphBuilder] The paragraph builder
      def bookmark(name)
        id = bookmark_id
        para = ParagraphBuilder.new(allocator: @allocator)
        para << Wordprocessingml::BookmarkStart.new(id: id, name: name)
        yield(para) if block_given?
        para << Wordprocessingml::BookmarkEnd.new(id: id)
        self << para
        para
      end

      # Create a footnote and return a Run with a footnoteReference.
      #
      # @param text [String] Footnote text
      # @yield [ParagraphBuilder] Builder for rich footnote content
      # @return [Wordprocessingml::Run] Run with footnote reference
      def footnote(text = nil, &block)
        @footnote_builder.footnote(text, &block)
      end

      # Create an endnote and return a Run with an endnoteReference.
      #
      # @param text [String] Endnote text
      # @yield [ParagraphBuilder] Builder for rich endnote content
      # @return [Wordprocessingml::Run] Run with endnote reference
      def endnote(text = nil, &block)
        @footnote_builder.endnote(text, &block)
      end

      # Apply or configure a document theme
      #
      # @param name [String, nil] Theme name to apply
      # @yield [ThemeBuilder] Builder for theme customization
      # @return [ThemeBuilder] The theme builder
      def theme(name = nil)
        tb = ThemeBuilder.new(self)
        tb.apply(name) if name
        yield(tb) if block_given?
        tb
      end

      # Define a paragraph style
      #
      # @param name [String] Style name
      # @param base_on [String] Base style (default 'Normal')
      # @yield [StyleBuilder] Builder for style configuration
      # @return [StyleBuilder] The style builder
      def define_style(name, base_on: "Normal")
        style = StyleBuilder.new(name, base_on: base_on)
        yield(style) if block_given?
        @model.styles_configuration.add_style(style.build)
        style
      end

      def title(value)
        @model.core_properties.title = value
        self
      end

      def author(value)
        @model.core_properties.creator = value
        self
      end

      def description(value)
        @model.core_properties.description = value
        self
      end

      def subject(value)
        @model.core_properties.subject = value
        self
      end

      def keywords(value)
        @model.core_properties.keywords = value
        self
      end

      def created(value)
        @model.core_properties.created = value
        self
      end

      def modified(value)
        @model.core_properties.modified = value
        self
      end

      # Apply a bundled styleset to the document
      #
      # @param name [String] Styleset name (e.g., 'formal', 'modern', 'elegant')
      # @param strategy [Symbol] Conflict resolution (:keep_existing, :replace, :rename)
      # @return [self]
      def apply_styleset(name, strategy: :keep_existing)
        @model.apply_styleset(name, strategy: strategy)
        self
      end

      # Insert a horizontal rule (paragraph with bottom border)
      #
      # @param style [String] Border style (default 'single')
      # @param color [String] Border color (default 'auto')
      # @param size [Integer] Border size in eighths of a point (default 6)
      # @return [self]
      def horizontal_rule(style: "single", color: "auto", size: 6)
        para = ParagraphBuilder.new(allocator: @allocator)
        para.borders(
          bottom: { style: style, color: color, size: size },
        )
        para.spacing(after: 0)
        self << para
        self
      end

      # Insert an inline image paragraph
      #
      # @param path [String] Path to image file
      # @param width [Integer, nil] Width in EMU (914400 = 1 inch)
      # @param height [Integer, nil] Height in EMU
      # @param alt_text [String, nil] Alternative text
      # @return [self]
      def image(path, width: nil, height: nil, alt_text: nil)
        para = Wordprocessingml::Paragraph.new
        para.runs << ImageBuilder.create_run(
          self, path, width: width, height: height, alt_text: alt_text
        )
        self << para
        self
      end

      # Insert a floating image paragraph
      #
      # @param path [String] Path to image file
      # @param width [Integer, nil] Width in EMU
      # @param height [Integer, nil] Height in EMU
      # @param alt_text [String, nil] Alternative text
      # @param align [Symbol, nil] Horizontal alignment (:left, :center, :right)
      # @param vertical_align [Symbol, nil] Vertical alignment (:top, :middle, :bottom)
      # @param wrap [Symbol] Text wrapping (:square, :none, :top_and_bottom)
      # @param behind_text [Boolean] Place image behind text
      # @return [self]
      def floating_image(path, width: nil, height: nil, alt_text: nil,
                         align: nil, vertical_align: nil, wrap: :square,
                         behind_text: false)
        para = Wordprocessingml::Paragraph.new
        para.runs << ImageBuilder.create_floating_run(
          self, path, width: width, height: height, alt_text: alt_text,
                      align: align, vertical_align: vertical_align, wrap: wrap,
                      behind_text: behind_text
        )
        self << para
        self
      end

      # Add a watermark to the document header
      #
      # @param text [String, nil] Watermark text (nil to clear)
      # @param font [String] Font name (default 'Calibri')
      # @param size [Integer] Font size in points (default 60)
      # @param color [String] Fill color hex (default 'D0D0D0')
      # @param opacity [String] Opacity '0.0' to '1.0' (default '0.3')
      # @param angle [Integer] Rotation angle in degrees (default -45)
      # @return [self]
      def watermark(text, font: "Calibri", size: 60, color: nil,
                    opacity: "0.3", angle: -45)
        headers = (@model.headers ||= {})
        return clear_watermark(headers) if text.nil?

        headers["default"] = watermark_header(text, font: font, size: size,
                                                    color: color, opacity: opacity,
                                                    angle: angle)
        self
      end

      # Create a comment, register it in the document's comments
      # collection (serialized to word/comments.xml on save), and anchor
      # it around the most recently added body paragraph with
      # commentRangeStart/commentRangeEnd markers and a CommentReference
      # run. With no preceding paragraph the comment stays unanchored.
      #
      # @param author [String] Comment author name
      # @param text [String, nil] Comment text
      # @param initials [String, nil] Author initials
      # @yield [CommentBuilder] Builder for rich comment content
      # @return [Comment] The created Comment model
      # Create a comment and store it in the document's comments
      # collection.
      #
      # Without `on:`, the comment is anchored around the yielded
      # paragraph (or the document's last paragraph when no block is
      # given). With `on:`, the comment is anchored around an existing
      # paragraph — anywhere in the document, including table cells.
      #
      # @param author [String] Comment author name
      # @param text [String, nil] Comment text
      # @param initials [String, nil] Author initials
      # @param on [Wordprocessingml::Paragraph, Integer, nil] Anchor
      #   target: a paragraph object, or an index into body paragraphs
      # @yield [CommentBuilder] Builder for rich comment content
      # @return [Comment] The created Comment model
      # @raise [ArgumentError] when `on` is neither a Paragraph nor an
      #   index of an existing body paragraph
      def comment(author:, text: nil, initials: nil, on: nil)
        cb = CommentBuilder.new(author: author, comment_id: comment_id,
                                initials: initials)
        cb << text if text
        yield(cb) if block_given?
        comment_obj = cb.build
        comments_part.add_comment(comment_obj)
        anchor_comment(comment_obj, on)
        comment_obj
      end

      # Create a text content control paragraph
      #
      # @param tag [String, nil] Developer tag
      # @param alias_name [String, nil] Display name
      # @param placeholder_text [String, nil] Placeholder text
      # @return [SdtBuilder] The SDT builder
      def content_control(tag: nil, alias_name: nil, placeholder_text: nil)
        sdt = SdtBuilder.text(
          tag: tag, alias_name: alias_name,
          placeholder_text: placeholder_text
        )
        @model.body.paragraphs.last&.sdts&.<<(sdt.build)
        sdt
      end

      # Create and configure bibliography sources
      #
      # @param style [String] Citation style (default 'APA')
      # @yield [BibliographyBuilder] Builder for source configuration
      # @return [BibliographyBuilder] The bibliography builder
      def bibliography(style: "APA")
        bib = BibliographyBuilder.new(style: style)
        yield(bib) if block_given?
        bib.attach(self)
        bib
      end

      # Insert a bibliography placeholder (SDT content control)
      #
      # @return [self]
      def bibliography_placeholder
        sdt = SdtBuilder.bibliography.build
        para = Wordprocessingml::Paragraph.new
        para.sdts << sdt
        self << para
        self
      end

      # Insert a chart into the document
      #
      # @param type [Symbol] Chart type (:bar, :line, :pie, default :bar)
      # @param width [Integer] Width in EMU (default 5486400 ≈ 6 inches)
      # @param height [Integer] Height in EMU (default 3200400 ≈ 3.5 inches)
      # @yield [ChartBuilder] Builder for chart configuration
      # @return [ChartBuilder] The chart builder
      def chart(type: :bar, width: nil, height: nil)
        cb = ChartBuilder.new(chart_type: type)
        cb.dimensions(width: width, height: height) if width || height
        yield(cb) if block_given?
        append_chart_paragraph(cb)
        cb
      end

      # Insert a page number paragraph
      #
      # @return [self]
      def page_number
        self << Builder.page_number_field
        self
      end

      # Insert a total pages paragraph
      #
      # @return [self]
      def total_pages
        self << Builder.total_pages_field
        self
      end

      # Insert a date paragraph
      #
      # @param format [String] Date format (default 'M/d/yyyy')
      # @return [self]
      def date_field(format: "M/d/yyyy")
        self << Builder.date_field(format: format)
        self
      end

      # Insert a time paragraph
      #
      # @param format [String] Time format (default 'h:mm:ss am/pm')
      # @return [self]
      def time_field(format: "h:mm:ss am/pm")
        self << Builder.time_field(format: format)
        self
      end

      # Save document to file
      #
      # @param path [String] Output file path
      def save(path)
        @model.to_file(path)
      end

      private

      def body_target_for(element)
        case element
        when Wordprocessingml::Paragraph, ParagraphBuilder
          [@model.body.paragraphs, "p"]
        when Wordprocessingml::Table, TableBuilder
          [@model.body.tables, "tbl"]
        else
          raise ArgumentError, "Cannot add #{element.class} to document"
        end
      end

      def prepare_body_element(element)
        if element.is_a?(ParagraphBuilder) || element.is_a?(TableBuilder)
          return element.build
        end

        element
      end

      def new_section_builder(existing, type)
        sec = SectionBuilder.new(document: existing ? nil : @model,
                                 final: true)
        sec.type = type
        sec
      end

      def apply_section(sec, existing)
        if existing
          # Repeated calls keep the first section properties.
          store_section_parts(sec)
        else
          @model.body.section_properties = sec.build
        end
      end

      def clear_watermark(headers)
        headers.delete("default")
        self
      end

      def watermark_header(text, font:, size:, color:, opacity:, angle:)
        para = WatermarkBuilder.build_paragraph(
          text, font: font, size: size, color: color,
                opacity: opacity, angle: angle
        )
        header = Wordprocessingml::Header.new
        header.paragraphs << para
        header
      end

      def anchor_comment(comment_obj, on)
        CommentAnchorer.anchor(comment_anchor_target(on),
                               comment_obj.comment_id)
        ensure_comment_reference_style
      end

      def store_section_parts(sec)
        sec.header_models.each do |type, hf|
          store_final_section_part(:header, type, hf)
        end
        sec.footer_models.each do |type, hf|
          store_final_section_part(:footer, type, hf)
        end
      end

      def bookmark_id
        return @allocator.alloc_bookmark_id if @allocator

        @bookmark_counter ||= 0
        @bookmark_counter += 1
        @bookmark_counter.to_s
      end

      def comment_id
        return @allocator.alloc_comment_id if @allocator

        @comment_counter ||= 0
        @comment_counter += 1
        @comment_counter.to_s
      end

      def append_chart_paragraph(chart_builder)
        run = Wordprocessingml::Run.new
        run.drawings << chart_builder.build_drawing(self)
        para = Wordprocessingml::Paragraph.new
        para.runs << run
        self << para
      end

      # The document-level API targets the final section. Parts used
      # by earlier sections must keep their content, even if shared.
      def store_final_section_part(kind, type, content)
        type = type.to_s
        if (part = find_section_part(kind, type))
          part.content = content
          part.loaded = false
        else
          append_section_part(kind, type, content)
        end
      end

      def find_section_part(kind, type)
        candidates, final_id = final_section_part_candidates(kind, type)
        part = candidates.find { |item| final_id && item.r_id == final_id }
        part || candidates.find { |item| item.type == type }
      end

      def append_section_part(kind, type, content)
        parts = @model.header_footer_parts
        parts << Docx::HeaderFooterPart.new(
          kind: kind, type: type, content: content,
          target: parts.next_target(kind)
        )
      end

      def final_section_part_candidates(kind, type)
        body = @model.body
        refs_method = "#{kind}_references"
        earlier_ids = earlier_section_part_ids(body, refs_method)
        final_ref = final_section_reference(body, refs_method, type)
        [section_part_candidates(kind, earlier_ids), final_ref&.r_id]
      end

      def earlier_section_part_ids(body, refs_method)
        body.paragraphs.each_with_object(Set.new) do |para, ids|
          collect_section_part_ids(para, refs_method, ids)
        end
      end

      def collect_section_part_ids(para, refs_method, ids)
        section = para.properties&.section_properties
        return unless section

        section.public_send(refs_method)&.each do |ref|
          ids.add(ref.r_id) if ref.r_id
        end
      end

      def final_section_reference(body, refs_method, type)
        refs = body.section_properties&.public_send(refs_method)
        refs&.find { |ref| ref.type == type }
      end

      def section_part_candidates(kind, earlier_ids)
        @model.header_footer_parts.of_kind(kind).reject do |part|
          earlier_ids.include?(part.r_id)
        end
      end

      # The document's comments collection, migrating legacy Array
      # storage (assigned by earlier builder versions) into a
      # CommentsPart so comments serialize to word/comments.xml.
      #
      # @return [Uniword::CommentsPart] The comments collection
      def comments_part
        case (existing = @model.comments)
        when Uniword::CommentsPart then existing
        when Array
          part = Uniword::CommentsPart.new
          existing.each { |c| part.add_comment(c) }
          @model.comments = part
        else
          @model.comments = Uniword::CommentsPart.new
        end
      end

      # Resolve the paragraph a comment anchors to: the explicit `on`
      # target when given, else the document's last body paragraph.
      def comment_anchor_target(on)
        return @model.body&.paragraphs&.last if on.nil?
        return on if on.is_a?(Wordprocessingml::Paragraph)
        return body_paragraph_at(on) if on.is_a?(Integer)

        raise ArgumentError,
              "comment target must be a Paragraph or paragraph index, " \
              "got #{on.class}"
      end

      def body_paragraph_at(index)
        @model.body&.paragraphs&.[](index) ||
          raise(ArgumentError, "no body paragraph at index #{index}")
      end

      # Register Word's built-in CommentReference character style when
      # absent, so the anchor run's rStyle resolves against styles.xml
      # (the reconciler strips dangling style references).
      #
      # @return [void]
      def ensure_comment_reference_style
        styles = @model.styles_configuration
        return if styles.style_by_id(CommentAnchorer::REFERENCE_STYLE)

        styles.add_style(comment_reference_style)
      end

      def comment_reference_style
        Wordprocessingml::Style.new(
          type: "character",
          styleId: CommentAnchorer::REFERENCE_STYLE,
          name: Wordprocessingml::StyleName.new(val: "annotation reference"),
          uiPriority: Wordprocessingml::UiPriority.new(val: 99),
          semiHidden: Wordprocessingml::SemiHidden.new,
          unhideWhenUsed: Wordprocessingml::UnhideWhenUsed.new,
        )
      end
    end
  end
end
