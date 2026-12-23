# frozen_string_literal: true

module Uniword
  module Transformation
    # Builds OOXML element objects from parsed HTML (Moxml nodes).
    #
    # Pure functions — no state, no side effects.
    # Used by HtmlToOoxmlConverter to construct OOXML paragraphs, tables, runs.
    #
    # Delegates formatting extraction to HtmlFormattingMapper.
    class HtmlElementBuilder
      # Block-level tags that become separate cell paragraphs.
      CELL_BLOCK_TAGS = ".//p | .//div | .//h1 | .//h2 | .//h3 | .//h4 | .//h5 | .//h6"

      # [attribute spellings, property setter] in application order. Each
      # setter receives the element and the value of the first present
      # spelling. The HTML source spells SDT attributes in either case.
      SDT_ATTRIBUTE_SETTERS = [
        [%w[showingplchdr ShowingPlcHdr], ->(props, _value) {
          props.showing_placeholder_header =
            Uniword::Wordprocessingml::StructuredDocumentTag::ShowingPlaceholderHeader.new
        }],
        [%w[temporary Temporary], ->(props, _value) {
          props.temporary = Uniword::Wordprocessingml::StructuredDocumentTag::Temporary.new
        }],
        [%w[docpart DocPart], ->(props, value) {
          placeholder = Uniword::Wordprocessingml::StructuredDocumentTag::Placeholder.new
          placeholder.doc_part =
            Uniword::Wordprocessingml::StructuredDocumentTag::DocPartReference.new(value: value)
          props.placeholder = placeholder
        }],
        [%w[text Text], ->(props, _value) {
          props.text = Uniword::Wordprocessingml::StructuredDocumentTag::Text.new(value: "whole")
        }],
        [%w[id ID], ->(props, value) {
          props.id = Uniword::Wordprocessingml::StructuredDocumentTag::Id.new(value: value.to_i)
        }],
        [%w[bibliography Bibliography], ->(props, _value) {
          props.bibliography = Uniword::Wordprocessingml::StructuredDocumentTag::Bibliography.new
        }],
      ].freeze
      Ractor.make_shareable(SDT_ATTRIBUTE_SETTERS)

      # Build an OOXML Paragraph from an HTML element.
      #
      # @param element [Moxml::Element] HTML element
      # @return [Uniword::Wordprocessingml::Paragraph, nil]
      def self.build_paragraph(element)
        paragraph = Uniword::Wordprocessingml::Paragraph.new

        apply_heading_style(paragraph, element)
        apply_css_style(paragraph, element)
        build_children(paragraph, element)

        has_content = paragraph.runs.any? ||
          paragraph.hyperlinks.any? ||
          paragraph.sdts.any?
        has_content ? paragraph : nil
      end

      # Build an OOXML Table from an HTML table element.
      #
      # Handles colspan → gridSpan and rowspan → vMerge with continuation
      # cell insertion. The grid layout is computed row-by-row to correctly
      # place vMerge continuation cells where HTML rowspan omits cells.
      #
      # @param html_table [Moxml::Element] HTML table element
      # @return [Uniword::Wordprocessingml::Table, nil]
      def self.build_table(html_table)
        rows = span_aware_rows(html_table)
        return nil if rows.empty?

        table = Uniword::Wordprocessingml::Table.new
        rows.each { |r| table.rows << r }
        table
      end

      # Every non-empty <tr>; `occupied` carries the rowspan grid state
      # (col_idx → remaining continuation rows) from row to row.
      def self.span_aware_rows(html_table)
        occupied = {}
        html_table.xpath(".//tr").filter_map do |html_row|
          row = build_span_aware_row(html_row, occupied)
          row unless row.cells.empty?
        end
      end

      # One <tr>: each cell lands after the vMerge continuation cells of
      # earlier rowspans. `occupied` carries the grid state across rows.
      def self.build_span_aware_row(html_row, occupied)
        row = Uniword::Wordprocessingml::TableRow.new
        col_idx = 0
        html_row.xpath(".//td | .//th").each do |html_cell|
          col_idx = append_span_cell(row, occupied, col_idx, html_cell)
        end
        fill_occupied_columns(row, occupied, col_idx)
        row
      end

      # Fills the columns an earlier rowspan still occupies with vMerge
      # continuation cells. Returns the next free column index.
      def self.fill_occupied_columns(row, occupied, col_idx)
        while occupied.key?(col_idx)
          row.cells << create_vmerge_continuation_cell
          occupied[col_idx] -= 1
          occupied.delete(col_idx) if occupied[col_idx] <= 0
          col_idx += 1
        end
        col_idx
      end

      # Appends one HTML cell and records its rowspan. Returns the next
      # column index.
      def self.append_span_cell(row, occupied, col_idx, html_cell)
        col_idx = fill_occupied_columns(row, occupied, col_idx)
        row.cells << build_cell(html_cell)
        record_rowspan(occupied, col_idx, html_cell)

        col_idx + cell_span(html_cell, "colspan")
      end

      def self.record_rowspan(occupied, col_idx, html_cell)
        rowspan = cell_span(html_cell, "rowspan")
        return unless rowspan > 1

        cell_span(html_cell, "colspan").times { |c| occupied[col_idx + c] = rowspan - 1 }
      end

      # Integer value of a colspan/rowspan attribute; 1 when absent.
      def self.cell_span(html_cell, name)
        html_cell.attribute(name)&.value&.to_i || 1
      end

      # Build an OOXML TableRow from an HTML tr element.
      #
      # @param html_row [Moxml::Element] HTML tr element
      # @return [Uniword::Wordprocessingml::TableRow, nil]
      def self.build_row(html_row)
        row = Uniword::Wordprocessingml::TableRow.new
        cells = []

        html_row.xpath(".//td | .//th").each do |html_cell|
          cell = build_cell(html_cell)
          cells << cell if cell
        end

        return nil if cells.empty?

        cells.each { |c| row.cells << c }
        row
      end

      # Build an OOXML TableCell from an HTML td/th element.
      #
      # Handles colspan → gridSpan, rowspan → vMerge restart, <th> → header.
      #
      # @param html_cell [Moxml::Element] HTML td/th element
      # @return [Uniword::Wordprocessingml::TableCell, nil]
      def self.build_cell(html_cell)
        cell = Uniword::Wordprocessingml::TableCell.new
        cell.header = html_cell.name.downcase == "th"

        apply_cell_spans(cell, html_cell)
        fill_cell_paragraphs(cell, html_cell)

        # Always return a cell, even if empty (preserves table structure)
        cell.paragraphs.empty? ? ensure_empty_cell(cell) : cell
      end

      # colspan → gridSpan, rowspan → vMerge restart.
      def self.apply_cell_spans(cell, html_cell)
        colspan = attr_value(html_cell, "colspan").to_i
        rowspan = attr_value(html_cell, "rowspan").to_i
        return if colspan <= 1 && rowspan <= 1

        cell.properties ||= Uniword::Wordprocessingml::TableCellProperties.new
        apply_grid_span(cell, colspan)
        apply_v_merge(cell, rowspan)
      end

      def self.apply_grid_span(cell, colspan)
        return unless colspan > 1

        cell.properties.grid_span = Uniword::Wordprocessingml::ValInt.new(value: colspan)
      end

      def self.apply_v_merge(cell, rowspan)
        return unless rowspan > 1

        cell.properties.v_merge = Uniword::Wordprocessingml::VMerge.new(value: "restart")
      end

      def self.fill_cell_paragraphs(cell, html_cell)
        html_cell.xpath(CELL_BLOCK_TAGS).each do |para_element|
          paragraph = build_paragraph(para_element)
          cell.paragraphs << paragraph if paragraph
        end
        append_text_paragraph(cell, html_cell) if cell.paragraphs.empty?
      end

      # A cell with no block content gets one paragraph from its text.
      def self.append_text_paragraph(cell, html_cell)
        text = html_cell.text.strip
        return if text.empty?

        para = Uniword::Wordprocessingml::Paragraph.new
        para.runs << create_run(text)
        cell.paragraphs << para
      end

      # Create a simple OOXML Run from text.
      #
      # @param text [String] Run text
      # @return [Uniword::Wordprocessingml::Run]
      def self.create_run(text)
        run = Uniword::Wordprocessingml::Run.new
        run.text = HtmlFormattingMapper.decode_entities(text)
        run
      end

      # Create an OOXML Run from an HTML element with inline formatting.
      #
      # @param element [Moxml::Element] HTML element
      # @return [Uniword::Wordprocessingml::Run, nil]
      def self.create_run_from_element(element)
        text = element.text.strip
        return nil if text.empty?

        decoded_text = HtmlFormattingMapper.decode_entities(text)
        props = HtmlFormattingMapper.collect_formatting(element)

        run = Uniword::Wordprocessingml::Run.new
        run.text = decoded_text
        run.properties = props if HtmlFormattingMapper.has_formatting?(props)
        run
      end

      # Create an OOXML SDT from an HTML w:sdt element.
      #
      # @param element [Moxml::Element] HTML w:sdt element
      # @return [Uniword::Wordprocessingml::StructuredDocumentTag, nil]
      def self.create_sdt_from_element(element)
        text = element.text.strip
        return nil if text.empty?

        sdt = Uniword::Wordprocessingml::StructuredDocumentTag.new
        sdt_props = parse_sdt_attributes(element)
        sdt.properties = sdt_props if sdt_props
        sdt.content = sdt_text_content(text)
        sdt
      end

      def self.sdt_text_content(text)
        content = Uniword::Wordprocessingml::StructuredDocumentTag::Content.new
        run = Uniword::Wordprocessingml::Run.new
        run.text = HtmlFormattingMapper.decode_entities(text)
        content.runs = [run]
        content
      end

      # Apply heading level style from tag name (h1-h6).
      def self.apply_heading_style(paragraph, element)
        return unless element.name.match?(/^h[1-6]$/)

        paragraph.properties ||=
          Uniword::Wordprocessingml::ParagraphProperties.new
        heading_num = element.name[1]
        paragraph.properties.style = "Heading#{heading_num}"
      end

      # Apply CSS class → OOXML style mapping.
      def self.apply_css_style(paragraph, element)
        css_class = element.attribute("class")&.value
        return unless css_class && !css_class.empty?

        mapped_style = HtmlFormattingMapper.map_css_class_to_style(css_class)
        return unless mapped_style

        paragraph.properties ||=
          Uniword::Wordprocessingml::ParagraphProperties.new
        paragraph.properties.style = mapped_style
      end

      # Build child nodes (text nodes and element nodes) into runs/SDTs/hyperlinks.
      #
      # Handles: <br> → Break run, <a href> → Hyperlink, <span class="MsoFootnoteReference">
      # → FootnoteReference run, <span class="MsoEndnoteReference"> → EndnoteReference run.
      def self.build_children(paragraph, element)
        element.children.each do |child|
          append_child_node(paragraph, child)
        end
      end

      def self.append_child_node(paragraph, child)
        if child.is_a?(Moxml::Text)
          append_text_run(paragraph, child)
        elsif child.is_a?(Moxml::Element)
          append_element_node(paragraph, child)
        end
      end

      def self.append_element_node(paragraph, child)
        case child.name.downcase
        when "w:sdt", "sdt" then append_sdt(paragraph, child)
        when "br" then paragraph.runs << create_break_run(child)
        when "a" then append_hyperlink(paragraph, child)
        when "span" then append_span(paragraph, child)
        when "img"
          # Images require binary data not available from HTML parsing; skip
        else
          append_run_from_element(paragraph, child)
        end
      end

      def self.append_text_run(paragraph, child)
        text = child.text.strip
        return if text.empty?

        paragraph.runs << create_run(text)
      end

      def self.append_sdt(paragraph, child)
        sdt = create_sdt_from_element(child)
        paragraph.sdts << sdt if sdt
      end

      def self.append_hyperlink(paragraph, child)
        hyperlink = create_hyperlink(child)
        paragraph.hyperlinks << hyperlink if hyperlink
      end

      def self.append_span(paragraph, child)
        if footnote_reference_span?(child)
          paragraph.runs << create_footnote_reference_run(child)
        elsif endnote_reference_span?(child)
          paragraph.runs << create_endnote_reference_run(child)
        else
          append_run_from_element(paragraph, child)
        end
      end

      def self.append_run_from_element(paragraph, element)
        run = create_run_from_element(element)
        paragraph.runs << run if run
      end

      # Ensure cell has at least one empty paragraph to preserve structure.
      def self.ensure_empty_cell(cell)
        cell.paragraphs << Uniword::Wordprocessingml::Paragraph.new
        cell
      end

      # Parse SDT attributes from HTML element. The source spells each
      # attribute in either case; the first present spelling wins.
      def self.parse_sdt_attributes(element)
        return nil if element.attributes.empty?

        sdt_props =
          Uniword::Wordprocessingml::StructuredDocumentTagProperties.new
        SDT_ATTRIBUTE_SETTERS.each do |names, apply|
          value = names.filter_map { |name| attr_value(element, name) }.first
          apply.call(sdt_props, value) if value
        end

        sdt_props
      end

      # Read an attribute value from a Moxml element by name.
      def self.attr_value(element, name)
        element.attribute(name)&.value
      end

      # Create a Run with Break from an HTML <br> element.
      #
      # @param element [Moxml::Element] <br> element
      # @return [Uniword::Wordprocessingml::Run]
      def self.create_break_run(element)
        run = Uniword::Wordprocessingml::Run.new
        brk = Uniword::Wordprocessingml::Break.new
        style = element.attribute("style")&.value.to_s
        clear = element.attribute("clear")&.value.to_s
        if style.include?("page-break-before") || style.include?("page-break-after") || clear == "all"
          brk.type = "page"
        end
        run.break = brk
        run
      end

      # Check if element is a footnote reference span.
      #
      # @param element [Moxml::Element]
      # @return [Boolean]
      def self.footnote_reference_span?(element)
        return false unless element.name.downcase == "span"

        element.attribute("class")&.value.to_s.split.include?("MsoFootnoteReference")
      end

      # Check if element is an endnote reference span.
      #
      # @param element [Moxml::Element]
      # @return [Boolean]
      def self.endnote_reference_span?(element)
        return false unless element.name.downcase == "span"

        element.attribute("class")&.value.to_s.split.include?("MsoEndnoteReference")
      end

      # Create a Run with FootnoteReference from an HTML footnote reference span.
      #
      # @param element [Moxml::Element] Span with MsoFootnoteReference class
      # @return [Uniword::Wordprocessingml::Run]
      def self.create_footnote_reference_run(element)
        run = Uniword::Wordprocessingml::Run.new
        id = extract_note_id(element) || "1"
        run.footnote_reference =
          Uniword::Wordprocessingml::FootnoteReference.new(id: id)
        run
      end

      # Create a Run with EndnoteReference from an HTML endnote reference span.
      #
      # @param element [Moxml::Element] Span with MsoEndnoteReference class
      # @return [Uniword::Wordprocessingml::Run]
      def self.create_endnote_reference_run(element)
        run = Uniword::Wordprocessingml::Run.new
        id = extract_note_id(element) || "1"
        run.endnote_reference =
          Uniword::Wordprocessingml::EndnoteReference.new(id: id)
        run
      end

      # Extract footnote/endnote ID from reference span element.
      #
      # Tries: nested <a href="#_ftnN">, then text content digits.
      #
      # @param element [Moxml::Element]
      # @return [String, nil]
      def self.extract_note_id(element)
        note_id_from_anchor(element) || note_id_from_text(element)
      end

      # Nested <a href="#_ftnN"> / <a href="#_ednN">: the trailing digits.
      def self.note_id_from_anchor(element)
        anchor = element.at_xpath('.//a[starts-with(@href, "#")]')
        return nil unless anchor

        href = anchor.attribute("href")&.value&.sub(/^#/, "")
        Regexp.last_match(1) if href =~ /(\d+)\s*$/
      end

      # Fall back to the first digit run in the text content.
      def self.note_id_from_text(element)
        element.text.strip =~ /(\d+)/ ? Regexp.last_match(1) : nil
      end

      # Create a Hyperlink from an HTML <a href> element.
      #
      # @param element [Moxml::Element] <a> element
      # @return [Uniword::Wordprocessingml::Hyperlink, nil]
      def self.create_hyperlink(element)
        href = element.attribute("href")&.value
        return nil unless href

        hyperlink = Uniword::Wordprocessingml::Hyperlink.new
        hyperlink.target = href
        element.children.each { |child| append_hyperlink_run(hyperlink, child) }

        hyperlink.runs.any? ? hyperlink : nil
      end

      def self.append_hyperlink_run(hyperlink, child)
        if child.is_a?(Moxml::Text)
          text = child.text.strip
          hyperlink.runs << create_run(text) unless text.empty?
        elsif child.is_a?(Moxml::Element)
          run = create_run_from_element(child)
          hyperlink.runs << run if run
        end
      end

      # Create a vMerge continuation cell (empty cell with vMerge, no val).
      #
      # @return [Uniword::Wordprocessingml::TableCell]
      def self.create_vmerge_continuation_cell
        cell = Uniword::Wordprocessingml::TableCell.new
        cell.properties = Uniword::Wordprocessingml::TableCellProperties.new
        cell.properties.v_merge = Uniword::Wordprocessingml::VMerge.new
        cell.paragraphs << Uniword::Wordprocessingml::Paragraph.new
        cell
      end
    end
  end
end
