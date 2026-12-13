# frozen_string_literal: true

module Uniword
  module Transformation
    # Converts OOXML elements (Paragraph, Table, Run, etc.) to Word HTML
    # for MHTML output.
    #
    # Extracted from OoxmlToMhtmlConverter for separation of responsibilities.
    #
    # @api private
    class MhtmlElementRenderer
      # In-text note references and note-body number markers
      # (<w:footnoteRef/> / <w:endnoteRef/>) share the same Word HTML
      # special-character span per note kind, so the note body keeps its
      # number placeholder in MHTML output.
      FOOTNOTE_REFERENCE_HTML =
        %(<span class="MsoFootnoteReference"><span style="mso-special-character:footnote"></span></span>)
      ENDNOTE_REFERENCE_HTML =
        %(<span class="MsoEndnoteReference"><span style="mso-special-character:endnote"></span></span>)

      def initialize(relationships = nil, image_parts = nil)
        @relationships = relationships
        @image_parts = image_parts
      end

      # Convert an OOXML element to HTML
      def element_to_html(element)
        case element
        when Uniword::Wordprocessingml::Paragraph
          paragraph_to_html(element)
        when Uniword::Wordprocessingml::Table
          table_to_html(element)
        else
          ""
        end
      end

      # Convert OOXML Paragraph to HTML
      def paragraph_to_html(paragraph)
        style_class = style_to_css_class(paragraph.style)

        content = paragraph_content_to_html(paragraph)

        # Use semantic heading tags for heading styles
        tag = heading_tag_for_style(paragraph.style)

        if content.strip.empty?
          %(<#{tag}#{style_class}><o:p>&nbsp;</o:p></#{tag}>)
        else
          %(<#{tag}#{style_class}>#{content}</#{tag}>)
        end
      end

      # Map heading styles to HTML heading tags
      def heading_tag_for_style(style)
        return "p" unless style

        HEADING_TAG_BY_STYLE.fetch(style_value_of(style), "p")
      end

      # Map heading/ISO h1-level document styles to their heading tags
      HEADING_TAG_BY_STYLE = {
        "Heading1" => "h1", "Heading2" => "h2", "Heading3" => "h3",
        "Heading4" => "h4", "Heading5" => "h5", "Heading6" => "h6",
        "Title" => "h1", "Title2" => "h1", "Subtitle" => "h2",
        "ANNEX" => "h1", "ForewordTitle" => "h1", "IntroTitle" => "h1",
        "section3" => "h1"
      }.freeze

      # Convert OOXML Run to HTML
      def run_to_html(run)
        special = special_run_html(run)
        return special if special

        content = renderable_content(run, render_run_content(run))
        return "" unless content

        apply_run_formatters(content, run)
      end

      # Render the core content of a run based on its type
      def render_run_content(run)
        return field_char_to_html(run) if run.field_char
        return instr_text_to_html(run) if run.instr_text
        return tab_to_html(run) if run.tab

        escape_html(run.text_string)
      end

      # Convert OOXML FootnoteReference to HTML
      def footnote_reference_to_html(_run)
        FOOTNOTE_REFERENCE_HTML
      end

      # Convert OOXML EndnoteReference to HTML
      def endnote_reference_to_html(_run)
        ENDNOTE_REFERENCE_HTML
      end

      # Automatic number marker at the start of a note body
      # (<w:footnoteRef/> / <w:endnoteRef/>): rendered with the same
      # special-character span as the in-text reference.
      def footnote_ref_to_html(_run)
        FOOTNOTE_REFERENCE_HTML
      end

      # Convert OOXML EndnoteRef to HTML
      def endnote_ref_to_html(_run)
        ENDNOTE_REFERENCE_HTML
      end

      # Convert OOXML Breaks to HTML, one <br> per Break element
      def break_to_html(breaks)
        Array(breaks).map do |brk|
          if brk.type == "page"
            %(<br clear="all" style="mso-special-character:line-break;page-break-before:always" />)
          else
            %(<br />)
          end
        end.join
      end

      # Convert OOXML FieldChar to HTML span
      def field_char_to_html(run)
        type = run.field_char.fldCharType
        style_attr = case type
                     when "begin" then "mso-element:field-begin"
                     when "separate" then "mso-element:field-separator"
                     when "end" then "mso-element:field-end"
                     else return ""
                     end
        %(<span style="#{style_attr}"></span>)
      end

      # Convert OOXML InstrText to HTML
      def instr_text_to_html(run)
        text = run.instr_text.text.to_s
        return "" if text.empty?

        escape_html(text)
      end

      # Convert OOXML Tab to HTML
      def tab_to_html(_run)
        # TOC tab leader: rendered as dotted leader
        %(<span style="mso-tab-count:1 dotted">. </span>)
      end

      # Convert an OOXML Drawing to HTML <img> tag
      def drawing_to_html(drawing)
        image_target = resolve_image_target(drawing_embed_id(drawing))
        return "" unless image_target

        %(<img src="#{image_target}"#{drawing_img_attrs(drawing)}>)
      end

      # Resolve image target path from image_parts
      def resolve_image_target(embed_id)
        return nil unless @image_parts

        @image_parts[embed_id]&.target
      end

      # Apply run formatting (text must already be HTML-escaped)
      # Uses HTML4 tags (<b>, <i>, <u>) for Word compatibility
      def apply_run_formatting(text, props)
        result = wrap_bold(text, props)
        result = wrap_italic(result, props)
        result = wrap_underline(result, props)
        result = wrap_color(result, props)
        result = wrap_font_size(result, props)
        wrap_font_family(result, props)
      end

      # Convert OOXML Hyperlink to HTML
      def hyperlink_to_html(hyperlink)
        url = resolve_hyperlink_url(hyperlink)
        return "" unless url

        content = hyperlink.runs.map { |r| run_to_html(r) }.join
        link_html = %(<a href="#{escape_html(url)}">#{content}</a>)

        # TOC hyperlinks (containing msotoctextspan1 runs) are wrapped in
        # MsoHyperlink span with mso-no-proof inner span
        if toc_hyperlink?(hyperlink)
          link_html = %(<span class="MsoHyperlink"><span style="mso-no-proof:yes">#{link_html}</span></span>)
        end

        link_html
      end

      # Check if a hyperlink is a TOC entry by inspecting its runs
      def toc_hyperlink?(hyperlink)
        hyperlink.runs.any? do |r|
          r.properties&.style&.value&.downcase == "msotoctextspan1"
        end
      end

      # Convert an OOXML OMath model to HTML (wrapped in stem span).
      # Accepts Omml::Models::CTOMath/OMath/OMathPara (the typed attribute
      # values on Paragraph) — anything responding to `to_xml` works.
      def omath_to_html(o_math)
        xml = o_math_to_xml_string(o_math)
        # Strip XML declaration and namespace prefixes for clean inline HTML
        xml = xml.gsub(/<\?[^>]+>\s*/, "")
        # Remove namespace declarations that Word HTML doesn't use
        xml = xml.gsub(/ xmlns(:[^=]+)?="[^"]+"/, "")
        # Ensure m: prefix on math elements for Word HTML compatibility
        %(<span class="stem">#{xml}</span>)
      end

      # Serialize an OMML model for the inline MHTML payload. A bare
      # Omml::Models::CTOMath serializes with its schema TYPE name as the
      # root element (`m:CT_OMath`); Word only accepts the m:oMath ELEMENT
      # there — inside a paragraph the DOCX writer emits oMath via the
      # paragraph mapping, so this root-level path is MHTML-only. Rename
      # the root tag so the equation survives the .doc round-trip.
      def o_math_to_xml_string(o_math)
        xml = o_math.to_xml
        xml.sub(/\A<\s*m?:CT_OMath/, "<m:oMath")
          .sub(/<\s*m?:CT_OMath([^>]*)\/>/, "<m:oMath\\1>")
          .sub(/<\/\s*m?:CT_OMath\s*>\z/, "</m:oMath>")
      end

      # Convert OOXML Table to HTML
      def table_to_html(table)
        rows = table.rows || []

        # Pre-compute vertical merge map: { [row_idx, col_idx] => :start | :continue }
        merge_map = build_vmerge_map(rows)

        rows_html = rows.each_with_index.map do |row, row_idx|
          table_row_to_html(row, row_idx, rows, merge_map)
        end.join("\n")

        <<~HTML
          <table>
          #{rows_html}
          </table>
        HTML
      end

      # Build a map of vMerge states for each cell position.
      # Returns { [row_idx, col_idx] => :start | :continue }
      # A cell with vMerge present whose cell-above does NOT have vMerge is :start.
      # A cell with vMerge present whose cell-above also has vMerge is :continue.
      def build_vmerge_map(rows)
        merge_map = {}
        above_has_vmerge = {}

        rows.each_with_index do |row, row_idx|
          record_row_vmerge(row, row_idx, merge_map, above_has_vmerge)
        end

        merge_map
      end

      # Compute rowspan for a vMerge start cell by counting continuation cells below.
      def compute_rowspan(rows, start_row_idx, col_idx, merge_map)
        return nil unless merge_map[[start_row_idx, col_idx]] == :start

        rowspan = 1
        ((start_row_idx + 1)...rows.size).each do |row_idx|
          break unless merge_map[[row_idx, col_idx]] == :continue

          rowspan += 1
        end

        rowspan > 1 ? rowspan : nil
      end

      # Convert OOXML TableCell to HTML
      # For simple cells (single plain paragraph), render text directly.
      # For complex cells (multiple paragraphs, styled text), wrap in <p>.
      # Nested tables (<w:tbl> inside <w:tc>) are rendered as <table>
      # inside the cell — dropping them silently loses the whole nested
      # table from the MHTML output while the DOCX keeps it.
      # Header cells (<th>) use <th> tag instead of <td>.
      #
      # @param cell [TableCell] The cell to render
      # @param rowspan [Integer, nil] Rowspan from vMerge computation
      def table_cell_to_html(cell, rowspan: nil)
        paragraphs = cell.paragraphs || []
        nested_tables = cell.tables || []
        attrs = cell_merge_attrs(cell, rowspan)

        if simple_cell?(paragraphs, nested_tables)
          simple_cell_html(cell, paragraphs.first, attrs)
        else
          complex_cell_html(cell, paragraphs, nested_tables, attrs)
        end
      end

      # Cell body HTML: paragraphs and nested tables in document order.
      # element_order (tracked by the builders and by lutaml's
      # mixed-content parse) drives the interleaving; models without it
      # fall back to paragraphs-then-tables. Content not represented in
      # element_order (appended programmatically after a parse) is
      # appended, so no cell content is ever dropped.
      def table_cell_content_to_html(cell, paragraphs, nested_tables)
        order = Array(cell.element_order)
        return unordered_cell_content(paragraphs, nested_tables) if order.empty?

        ordered_cell_content(paragraphs, nested_tables, order)
      end

      # Check if a paragraph is simple enough to render without <p> wrapping
      # in a table cell. Single paragraphs with inline content (runs, hyperlinks)
      # are considered simple. Only block-level structures (SDTs, oMathPara)
      # make it complex.
      def simple_cell_paragraph?(para)
        return true if para.runs.empty? && para.hyperlinks.empty?
        return false if block_level_paragraph?(para)

        true
      end

      # Convert OOXML SDT block to inline MHT SDT
      def sdt_to_inline_html(sdt)
        return "" unless sdt.content

        text = extract_sdt_text(sdt.content)
        sdt_open = %(<w:sdt#{build_sdt_attrs(sdt.properties)}><w:sdtPr></w:sdtPr>)

        if text.empty?
          %(#{sdt_open}</w:sdt>)
        else
          %(#{sdt_open}<w:sdtContent><span>#{escape_html(text)}</span></w:sdtContent></w:sdt>)
        end
      end

      # Map OOXML character style IDs (lowercase) to HTML class names
      # Note: "Hyperlink" style is NOT mapped here — it applies to runs inside
      # hyperlinks and should not produce visible span wrappers. The MsoHyperlink
      # class is only used on the wrapper span around <a> elements in TOC entries.
      RUN_STYLE_CLASS_MAP = {
        "zzmovetofollowing" => "zzMoveToFollowing",
        "stem" => "stem",
        "msofootnotereference" => "MsoFootnoteReference",
        "msotoctextspan1" => "MsoTocTextSpan",
      }.freeze

      # Convert OOXML run style ID to HTML class name
      def run_style_to_class(style_id)
        RUN_STYLE_CLASS_MAP.fetch(style_id.downcase, style_id)
      end

      # Map OOXML paragraph style ID to Word HTML CSS class
      # OOXML style IDs are used directly as CSS class names.
      PARAGRAPH_STYLE_CLASS_MAP = {
        "Heading1" => "MsoHeading1",
        "Heading2" => "MsoHeading2",
        "Heading3" => "MsoHeading3",
        "Heading4" => "MsoHeading4",
        "Heading5" => "MsoHeading5",
        "Heading6" => "MsoHeading6",
        "TOC1" => "MsoToc1",
        "TOC2" => "MsoToc2",
        "TOC3" => "MsoToc3",
        "TOC4" => "MsoToc4",
        "TOC5" => "MsoToc5",
        "TOC6" => "MsoToc6",
        "TOC7" => "MsoToc7",
        "TOC8" => "MsoToc8",
        "TOC9" => "MsoToc9",
        "zzSTDTitle" => "zzSTDTitle1",
        "FootnoteText" => "MsoFootnoteText",
        "h2annex" => "h2Annex",
        "h3annex" => "h3Annex",
        "h4annex" => "h4Annex",
        "h5annex" => "h5Annex",
        "note" => "Note",
        "figuretitle" => "FigureTitle",
        "tabletitle" => "TableTitle",
        "biblio" => "Biblio",
        "Normaali" => "MsoNormal",
      }.freeze

      # element_order names rendered from their own paragraph collection
      # (runs, the fourth inline kind, dispatch through the run renderer).
      INLINE_PART_SOURCES = %w[hyperlink oMath oMathPara sdt].freeze

      # Map OOXML style to CSS class
      def style_to_css_class(style)
        return " class=MsoNormal" unless style

        value = style_value_of(style)

        css_class = PARAGRAPH_STYLE_CLASS_MAP[value]
        return " class=#{css_class}" if css_class

        iso_style_css_class(value)
      end

      private

      # Breaks, drawings and note markers render without any character
      # formatting or style-class wrapping. (Parsed runs hold [] for
      # absent collections, so check emptiness.)
      def special_run_html(run)
        return break_to_html(run.break) if Array(run.break).any?
        return drawing_to_html(run.drawings.first) if run.drawings&.any?
        return note_marker_html(run) if note_ref?(run)

        nil
      end

      def note_ref?(run)
        run.footnote_reference || run.endnote_reference ||
          run.footnote_ref || run.endnote_ref
      end

      def note_marker_html(run)
        if run.footnote_reference || run.footnote_ref
          FOOTNOTE_REFERENCE_HTML
        else
          ENDNOTE_REFERENCE_HTML
        end
      end

      # Empty runs render nothing at all unless they carry bold/italic
      # formatting — those render as empty <b>/<i> markers.
      def renderable_content(run, content)
        return content unless content.nil? || content.empty?

        empty_formatted_run?(run) ? "" : nil
      end

      def empty_formatted_run?(run)
        props = run.properties
        return false unless props

        [props.bold, props.italic].any?
      end

      # Character-level formatting plus style class wrapping. Field chars
      # and tabs get style classes but no formatting.
      def apply_run_formatters(content, run)
        props = run.properties
        return content unless props

        content = apply_run_formatting(content, props) unless run.field_char || run.tab

        wrap_style_class(content, run, props)
      end

      def wrap_style_class(content, run, props)
        style_value = props.style&.value
        return content unless style_value

        return content if internal_style_wrapper?(style_value.downcase, run)

        %(<span class="#{run_style_to_class(style_value)}">#{content}</span>)
      end

      # Internal OOXML styles (stem, hyperlink) must not produce visible
      # HTML class wrappers; neither do empty "stem" spacer runs.
      def internal_style_wrapper?(style_id, run)
        return true if %w[stem hyperlink].include?(style_id)
        return true if style_id == "stem" && run.text_string.strip.empty?

        false
      end

      # Bold/Italic: use <b>/<i> (HTML4) instead of <strong>/<em> (HTML5)
      def wrap_bold(text, props)
        return text unless props.bold && props.bold.value != false

        "<b>#{text}</b>"
      end

      def wrap_italic(text, props)
        return text unless props.italic && props.italic.value != false

        "<i>#{text}</i>"
      end

      def wrap_underline(text, props)
        return text unless props.underline&.value

        "<u>#{text}</u>"
      end

      def wrap_color(text, props)
        return text unless props.color&.value

        %(<span style="color:#{props.color.value}">#{text}</span>)
      end

      def wrap_font_size(text, props)
        return text unless props.size&.value

        %(<span style="font-size:#{props.size.value.to_f / 2}pt">#{text}</span>)
      end

      def wrap_font_family(text, props)
        font = run_font_name(props)
        return text unless font

        %(<span style="font-family:'#{font}'">#{text}</span>)
      end

      def run_font_name(props)
        font = props.font
        return font.ascii if font.is_a?(Uniword::Properties::RunFonts)
        return font if font.is_a?(String) && !font.empty?

        nil
      end

      # Follow inline → graphic → picture → blipFill → blip to the
      # embedded image relationship id.
      def drawing_embed_id(drawing)
        inline = drawing.inline
        return unless inline

        picture_blip(inline)&.embed
      end

      def picture_blip(inline)
        pic = inline.graphic&.graphic_data&.picture

        pic&.blip_fill&.blip
      end

      # Image dimensions from the extent (EMU to px: 1px = 9525 EMU) and
      # the alt text. No alt attribute at all when the drawing carries no
      # description — an empty alt says "decorative", which is a claim
      # about the image we have no grounds to make.
      def drawing_img_attrs(drawing)
        alt = drawing.alt_text ? %( alt="#{escape_xml(drawing.alt_text)}") : ""
        "#{alt}#{image_size_style(drawing.inline&.extent)}"
      end

      def image_size_style(extent)
        declarations = image_size_declarations(extent)
        return "" if declarations.empty?

        " style='#{declarations.join(';')}'"
      end

      def image_size_declarations(extent)
        return [] unless extent

        { "width" => extent.cx, "height" => extent.cy }.filter_map do |prop, emu|
          "#{prop}:#{emu_to_px(emu)}px" if emu
        end
      end

      def emu_to_px(emu)
        (emu.to_i / 9525.0).round
      end

      # Render one <tr>; vMerge continuation cells are skipped — they are
      # absorbed by the start cell's rowspan.
      def table_row_to_html(row, row_idx, rows, merge_map)
        cells_html = (row.cells || []).each_with_index.filter_map do |cell, col_idx|
          next if merge_map[[row_idx, col_idx]] == :continue

          rowspan = compute_rowspan(rows, row_idx, col_idx, merge_map)

          table_cell_to_html(cell, rowspan: rowspan)
        end.join

        %(<tr>#{cells_html}</tr>)
      end

      def record_row_vmerge(row, row_idx, merge_map, above_has_vmerge)
        (row.cells || []).each_with_index do |cell, col_idx|
          state = vmerge_state(cell, above_has_vmerge[col_idx])
          merge_map[[row_idx, col_idx]] = state if state
          above_has_vmerge[col_idx] = cell_has_vmerge?(cell)
        end
      end

      def vmerge_state(cell, above_has_vmerge)
        return unless cell_has_vmerge?(cell)

        above_has_vmerge ? :continue : :start
      end

      def cell_has_vmerge?(cell)
        !cell.properties&.v_merge.nil?
      end

      # Merge attributes: colspan from gridSpan, rowspan from vMerge start.
      def cell_merge_attrs(cell, rowspan)
        attrs = grid_span_attr(cell) + rowspan_attr(rowspan)

        attrs.empty? ? "" : " #{attrs.join(' ')}"
      end

      def grid_span_attr(cell)
        span = cell.properties&.grid_span&.value
        return [] unless span && span.to_i > 1

        ["colspan=#{span}"]
      end

      def rowspan_attr(rowspan)
        rowspan ? ["rowspan=#{rowspan}"] : []
      end

      def cell_tag(cell)
        cell.header ? "th" : "td"
      end

      # Simple cell: render text content directly (no <p> wrapping)
      def simple_cell?(paragraphs, nested_tables)
        nested_tables.empty? && paragraphs.size == 1 &&
          simple_cell_paragraph?(paragraphs.first)
      end

      def simple_cell_html(cell, paragraph, attrs)
        tag = cell_tag(cell)
        content = paragraph_content_to_html(paragraph)

        %(<#{tag}#{attrs}>#{content}</#{tag}>)
      end

      def complex_cell_html(cell, paragraphs, nested_tables, attrs)
        tag = cell_tag(cell)
        content = table_cell_content_to_html(cell, paragraphs, nested_tables)

        <<~HTML
          <#{tag}#{attrs}>
          #{content}
          </#{tag}>
        HTML
      end

      def unordered_cell_content(paragraphs, nested_tables)
        paragraph_htmls = paragraphs.map { |para| paragraph_to_html(para) }
        table_htmls = nested_tables.map { |tbl| table_to_html(tbl) }

        (paragraph_htmls + table_htmls).join("\n")
      end

      def ordered_cell_content(paragraphs, nested_tables, order)
        indexes = Hash.new(0)

        ordered = order.filter_map do |entry|
          ordered_cell_part(entry, paragraphs, nested_tables, indexes) if entry.element?
        end

        (ordered + leftover_cell_parts(paragraphs, nested_tables, indexes)).join("\n")
      end

      def ordered_cell_part(entry, paragraphs, nested_tables, indexes)
        case entry.name
        when "p"
          render_indexed(paragraphs, indexes, "p") { |para| paragraph_to_html(para) }
        when "tbl"
          render_indexed(nested_tables, indexes, "tbl") { |tbl| table_to_html(tbl) }
        end
      end

      def render_indexed(collection, indexes, key)
        item = collection[indexes[key]]
        indexes[key] += 1

        yield(item) if item
      end

      def leftover_cell_parts(paragraphs, nested_tables, indexes)
        para_htmls = paragraphs.drop(indexes["p"]).map { |para| paragraph_to_html(para) }
        table_htmls = nested_tables.drop(indexes["tbl"]).map { |tbl| table_to_html(tbl) }

        para_htmls + table_htmls
      end

      # oMathPara and SDTs are block-level and need <p> wrapping.
      def block_level_paragraph?(para)
        para.o_math_paras&.any? || para.sdts&.any?
      end

      # Direct mapping for known ISO paragraph styles; other OOXML style
      # IDs are used directly as CSS class names.
      def iso_style_css_class(value)
        case value
        when "Title", "Title2" then " class=MsoTitle"
        when "Subtitle" then " class=MsoSubtitle"
        else " class=#{value}"
        end
      end

      def style_value_of(style)
        style.is_a?(String) ? style : style.to_s
      end

      # Render paragraph content (runs, hyperlinks, SDTs, oMath) in the
      # document order captured by `paragraph.element_order`.
      #
      # Walking element_order (rather than `build_position_map` keyed on
      # run_position) keeps MHTML positioning in lockstep with the DOCX
      # serializer, which is the single source of truth for interleaving.
      # It also handles inline math, which is now an Omml::Models::CTOMath
      # instance without a run_position attribute.
      def paragraph_content_to_html(paragraph)
        order = paragraph.element_order
        return paragraph_content_to_html_legacy(paragraph) if order.nil? || order.empty?

        indexes = Hash.new(0)

        parts = order.filter_map do |entry|
          ordered_paragraph_part(paragraph, entry.name, indexes) if entry.element?
        end

        (parts + leftover_paragraph_parts(paragraph, indexes)).join
      end

      def ordered_paragraph_part(paragraph, entry_name, indexes)
        return render_run_part(paragraph, indexes) if entry_name == "r"
        return inline_part_html(paragraph, entry_name, indexes) if INLINE_PART_SOURCES.include?(entry_name)

        nil
      end

      def render_run_part(paragraph, indexes)
        run = paragraph.runs[indexes["r"]]
        indexes["r"] += 1
        return unless run

        if run.is_a?(Uniword::Wordprocessingml::StructuredDocumentTag)
          sdt_to_inline_html(run)
        else
          run_to_html(run)
        end
      end

      # Hyperlinks, inline math and SDTs each advance a per-kind index
      # over their paragraph collection and render via their converter.
      def inline_part_html(paragraph, entry_name, indexes)
        item = paragraph_collection(paragraph, entry_name)[indexes[entry_name]]
        return unless item

        indexes[entry_name] += 1

        render_inline_item(item, entry_name)
      end

      def paragraph_collection(paragraph, entry_name)
        case entry_name
        when "hyperlink" then paragraph.hyperlinks
        when "oMath" then paragraph.o_maths
        when "oMathPara" then paragraph.o_math_paras
        else paragraph.sdts
        end
      end

      def render_inline_item(item, entry_name)
        case entry_name
        when "hyperlink" then hyperlink_to_html(item)
        when "oMath", "oMathPara" then omath_to_html(item)
        else sdt_to_inline_html(item)
        end
      end

      # Defensive: emit any math/SDTs not represented in element_order.
      def leftover_paragraph_parts(paragraph, indexes)
        math_htmls = paragraph.o_math_paras.drop(indexes["oMathPara"]).map do |omp|
          omath_to_html(omp)
        end
        sdt_htmls = paragraph.sdts.drop(indexes["sdt"]).map do |sdt|
          sdt_to_inline_html(sdt)
        end

        math_htmls + sdt_htmls
      end

      # Fallback for Paragraphs constructed without element_order tracking
      # (older code paths). Preserves the previous behavior of appending
      # inline math/hyperlinks at the end.
      def paragraph_content_to_html_legacy(paragraph)
        run_count = paragraph.runs.size
        hl_by_pos = build_position_map(paragraph.hyperlinks, run_count)

        runs_html = paragraph.runs.each_with_index.flat_map do |run, idx|
          legacy_run_parts(run, idx, hl_by_pos)
        end

        (runs_html + legacy_trailing_parts(paragraph, hl_by_pos, run_count)).join
      end

      def legacy_run_parts(run, idx, hl_by_pos)
        parts = hyperlinks_at(hl_by_pos, idx)
        parts << inline_run_html(run)

        parts
      end

      def hyperlinks_at(hl_by_pos, pos)
        Array(hl_by_pos[pos]).map { |hl| hyperlink_to_html(hl) }
      end

      def inline_run_html(run)
        if run.is_a?(Uniword::Wordprocessingml::StructuredDocumentTag)
          sdt_to_inline_html(run)
        else
          run_to_html(run)
        end
      end

      # Hyperlinks without run positions and inline math append at the end.
      def legacy_trailing_parts(paragraph, hl_by_pos, run_count)
        hyperlinks_at(hl_by_pos, run_count) + legacy_math_htmls(paragraph)
      end

      def legacy_math_htmls(paragraph)
        math_htmls = paragraph.o_maths.map { |om| omath_to_html(om) }
        math_htmls += paragraph.o_math_paras.map { |omp| omath_to_html(omp) }
        math_htmls.concat(paragraph.sdts.map { |sdt| sdt_to_inline_html(sdt) })
      end

      # Build position-indexed map from elements that have run_position markers
      def build_position_map(elements, fallback_pos)
        by_pos = {}
        elements.each do |el|
          pos = el.run_position if el.is_a?(Uniword::HasRunPosition)
          pos ||= fallback_pos
          by_pos[pos] ||= []
          by_pos[pos] << el
        end
        by_pos
      end

      # Resolve hyperlink URL from relationship or anchor
      def resolve_hyperlink_url(hyperlink)
        return "##{hyperlink.anchor}" if hyperlink.anchor

        external_target_for(hyperlink)
      end

      def external_target_for(hyperlink)
        return unless hyperlink.id && @relationships

        external_rel_target(hyperlink.id)
      end

      def external_rel_target(rel_id)
        rel = @relationships.relationships.find { |r| r.id == rel_id }
        return rel.target if rel&.target_mode == "External"

        nil
      end

      # Extract text from SDT content
      def extract_sdt_text(content)
        return "" unless content

        xml = content.to_xml
        doc = Moxml.new.parse_html(xml)
        doc.text.gsub(/\s+/, " ").strip
      end

      # Build SDT attribute string
      def build_sdt_attrs(props)
        return "" unless props

        attrs = sdt_id_attr(props) + sdt_flag_attrs(props) +
          sdt_doc_part_attr(props) + sdt_label_attrs(props)

        attrs.empty? ? "" : " #{attrs.join(' ')}"
      end

      def sdt_id_attr(props)
        props.id&.value ? [%(w:id="#{props.id.value}")] : []
      end

      # Showing-placeholder and temporary SDTs render boolean markers.
      def sdt_flag_attrs(props)
        attrs = []
        attrs << 'w:showingPlcHdr="t"' if props.showing_placeholder_header&.on?
        attrs << 'w:temporary="t"' if props.temporary&.on?

        attrs
      end

      def sdt_doc_part_attr(props)
        doc_part = props.placeholder&.doc_part
        return [] unless doc_part&.value

        [%(w:docPart="#{doc_part.value}")]
      end

      def sdt_label_attrs(props)
        attrs = []
        attrs << %(w:tag="#{escape_xml(props.tag.value)}") if props.tag&.value
        attrs << %(w:alias="#{escape_xml(props.alias_name.value)}") if props.alias_name&.value

        attrs
      end

      # Escape HTML special characters
      def escape_html(text)
        text.to_s
          .gsub("&", "&amp;")
          .gsub("<", "&lt;")
          .gsub(">", "&gt;")
          .gsub('"', "&quot;")
          .gsub("'", "&#39;")
      end

      # Escape XML special characters
      def escape_xml(text)
        text.to_s
          .gsub("&", "&amp;")
          .gsub("<", "&lt;")
          .gsub(">", "&gt;")
          .gsub('"', "&quot;")
          .gsub("'", "&apos;")
      end
    end
  end
end
