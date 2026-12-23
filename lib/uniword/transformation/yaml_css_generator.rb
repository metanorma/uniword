# frozen_string_literal: true

module Uniword
  module Transformation
    # Generates Word HTML4 CSS from YAML style configuration hashes.
    #
    # Converts OOXML style definitions (paragraph/character properties) to CSS
    # rules suitable for MHTML output. Produces @font-face declarations,
    # paragraph/heading/character style rules, @page definitions, and @list
    # definitions.
    #
    # @example Generate CSS from YAML configs
    #   generator = YamlCssGenerator.new(
    #     styles: YAML.load_file("styles.yml"),
    #     doc_defaults: YAML.load_file("doc_defaults.yml"),
    #     numbering: YAML.load_file("numbering.yml")
    #   )
    #   css = generator.generate
    #
    # @api private
    class YamlCssGenerator
      # Static @font-face declarations for common ISO fonts.
      FONT_FACE_LIBRARY = {
        "Arial" => <<~CSS,
          @font-face {
            font-family: Arial;
            panose-1: 2 11 6 4 2 2 2 2 2 4;
            mso-font-charset: 0;
            mso-generic-font-family: swiss;
            mso-font-pitch: variable;
            mso-font-signature: -536859905 -1073711037 9 0 511 0;
          }
        CSS
        "Courier New" => <<~CSS,
          @font-face {
            font-family: "Courier New";
            panose-1: 2 7 3 9 2 2 5 2 4 4;
            mso-font-charset: 0;
            mso-generic-font-family: roman;
            mso-font-pitch: fixed;
            mso-font-signature: -536859905 -1073711037 9 0 511 0;
          }
        CSS
        "Cambria Math" => <<~CSS,
          @font-face {
            font-family: "Cambria Math";
            panose-1: 2 4 5 3 5 4 6 3 2 4;
            mso-font-charset: 0;
            mso-generic-font-family: roman;
            mso-font-pitch: variable;
            mso-font-signature: -536870145 1107305727 0 0 415 0;
          }
        CSS
        "Calibri" => <<~CSS,
          @font-face {
            font-family: Calibri;
            panose-1: 2 15 5 2 2 2 4 3 2 4;
            mso-font-charset: 0;
            mso-generic-font-family: swiss;
            mso-font-pitch: variable;
            mso-font-signature: -536870145 1073786111 1 0 415 0;
          }
        CSS
        "Cambria" => <<~CSS,
          @font-face {
            font-family: Cambria;
            panose-1: 2 4 5 3 5 4 6 3 2 4;
            mso-font-charset: 0;
            mso-generic-font-family: roman;
            mso-font-pitch: variable;
            mso-font-signature: -536870145 1073743103 0 0 415 0;
          }
        CSS
        "Segoe UI" => <<~CSS,
          @font-face {
            font-family: "Segoe UI";
            panose-1: 2 11 5 2 4 2 4 2 2 3;
            mso-font-charset: 0;
            mso-generic-font-family: swiss;
            mso-font-pitch: variable;
            mso-font-signature: -469750017 -1073683329 9 0 511 0;
          }
        CSS
        "Times New Roman" => <<~CSS,
          @font-face {
            font-family: "Times New Roman";
            panose-1: 2 2 6 3 5 4 5 2 3 4;
            mso-font-charset: 0;
            mso-generic-font-family: roman;
            mso-font-pitch: variable;
            mso-font-signature: -536870145 1073743103 0 0 415 0;
          }
        CSS
        "SimSun" => <<~CSS,
          @font-face {
            font-family: "SimSun";
            panose-1: 2 1 6 0 3 1 1 1 1 1;
            mso-font-charset: 134;
            mso-generic-font-family: auto;
            mso-font-pitch: variable;
            mso-font-signature: 515 135135232 16 0 262144 0;
          }
        CSS
        "SimHei" => <<~CSS,
          @font-face {
            font-family: "SimHei";
            panose-1: 2 1 6 9 6 1 1 1 1 1;
            mso-font-charset: 134;
            mso-generic-font-family: modern;
            mso-font-pitch: fixed;
            mso-font-signature: 515 135135232 16 0 262144 0;
          }
        CSS
        "MS Mincho" => <<~CSS,
          @font-face {
            font-family: "MS Mincho";
            panose-1: 2 2 6 9 4 2 5 8 3 4;
            mso-font-charset: 128;
            mso-generic-font-family: roman;
            mso-font-pitch: fixed;
            mso-font-signature: -536870145 1791491579 134217746 0 131231 0;
          }
        CSS
        "Malgun Gothic" => <<~CSS,
          @font-face {
            font-family: "Malgun Gothic";
            panose-1: 2 11 5 3 2 0 0 2 0 4;
            mso-font-charset: 129;
            mso-generic-font-family: swiss;
            mso-font-pitch: variable;
            mso-font-signature: -1879048145 701988091 18 0 524289 0;
          }
        CSS
        "Cambria serif" => <<~CSS,
          @font-face {
            font-family: "Cambria", serif;
            panose-1: 2 2 6 9 4 2 5 8 3 4;
            mso-font-charset: 128;
            mso-generic-font-family: roman;
            mso-font-pitch: fixed;
            mso-font-signature: -536870145 1791491579 134217746 0 131231 0;
          }
        CSS
      }.freeze

      # Default font-family declaration based on primary font
      DEFAULT_FONT_FAMILY = '"Cambria", serif'
      DEFAULT_FAREAST_FONT = '"SimSun", serif'

      # Style keys with an mso-style-* metadata declaration, in emission order.
      STYLE_META_DECLARATIONS = {
        "quick_format" => ->(_value) { "  mso-style-qformat: yes;" },
        "name" => ->(value) { %(  mso-style-name: "#{value}";) },
        "based_on" => ->(value) { %(  mso-style-parent: "#{value}";) },
        "linked_style" => ->(value) { %(  mso-style-link: "#{value}";) },
        "next_style" => ->(value) { "  mso-style-next: #{value};" },
        "ui_priority" => ->(value) { "  mso-style-priority: #{value};" },
        "semi_hidden" => ->(_value) { "  mso-style-noshow: yes;" },
      }.freeze
      Ractor.make_shareable(STYLE_META_DECLARATIONS)

      # The same for character styles, in their emission order.
      CHAR_STYLE_META_DECLARATIONS = {
        "name" => ->(value) { %(  mso-style-name: "#{value}";) },
        "ui_priority" => ->(value) { "  mso-style-priority: #{value};" },
        "semi_hidden" => ->(_value) { "  mso-style-noshow: yes;" },
        "linked_style" => ->(value) { %(  mso-style-link: "#{value}";) },
      }.freeze
      Ractor.make_shareable(CHAR_STYLE_META_DECLARATIONS)

      ALIGNMENT_KEYWORDS = {
        "both" => "justify", "left" => "left", "center" => "center",
        "right" => "right", "distribute" => "justify"
      }.freeze

      # ISO-specific paragraph styles emitted by name, in this order.
      ISO_PARAGRAPH_STYLES = %w[
        ForewordTitle IntroTitle BiblioTitle ANNEX
        a2 a3 a4 a5 a6
        Note Example Code Formula Definition Terms TermNum
        FigureTitle AnnexFigureTitle Tabletitle AnnexTableTitle
        Tablebody BodyText ForewordText Source List ListParagraph
        zzSTDTitle zzContents zzCopyright Header Footer
        NormalWeb BalloonText Caption
      ].freeze

      # Paragraph styles whose rules are emitted by name; every other
      # paragraph style follows in configuration order.
      NAMED_PARAGRAPH_STYLES = (
        ["Normal"] + (1..6).map { |n| "Heading#{n}" } +
        (1..9).map { |n| "TOC#{n}" } + ISO_PARAGRAPH_STYLES
      ).freeze
      Ractor.make_shareable(NAMED_PARAGRAPH_STYLES)

      LIST_LEVEL_FORMATS = {
        "bullet" => "mso-level-number-format: bullet;",
        "upperLetter" => "mso-level-number-format: alpha-upper;",
        "lowerLetter" => "mso-level-number-format: alpha-lower;",
        "upperRoman" => "mso-level-number-format: roman-upper;",
        "lowerRoman" => "mso-level-number-format: roman-lower;",
      }.freeze

      # @param styles [Hash] Parsed styles.yml content
      # @param doc_defaults [Hash] Parsed doc_defaults.yml content
      # @param numbering [Hash, nil] Parsed numbering.yml content
      def initialize(styles:, doc_defaults:, numbering: nil)
        style_lib = styles["style_library"] || styles
        @para_styles = style_lib["paragraph_styles"] || {}
        @char_styles = style_lib["character_styles"] || {}
        @doc_defaults = doc_defaults["run_properties"] || {}
        @numbering = numbering
        @defaults = resolve_defaults
        @normal_spacing_after = @para_styles.dig("Normal",
                                                 "paragraph_properties", "spacing", "after") || "6.0"
      end

      # Generate complete CSS string for MHTML output.
      def generate
        parts = ["@charset \"UTF-8\";", generate_font_faces, "/* Style Definitions */"]
        parts.push(generate_all_styles, generate_page_section, generate_list_section,
                   generate_mso_normal_table, generate_list_containers, generate_ol_ul)
        parts.compact.join("\n")
      end

      private

      # Resolve default run properties from doc_defaults merged with Normal style.
      def resolve_defaults
        merged = @doc_defaults.merge(@para_styles.dig("Normal", "run_properties") || {})
        default_fonts(merged).merge(default_locale(merged))
      end

      def default_fonts(merged)
        {
          ascii_font: merged.dig("fonts", "ascii") || "Cambria",
          hansi_font: merged.dig("fonts", "hAnsi") || "Cambria",
          fareast_font: merged.dig("fonts", "eastAsia") || "Calibri",
          bidi_font: merged.dig("fonts", "cs") || "Times New Roman",
        }
      end

      def default_locale(merged)
        {
          font_size: merged["font_size"] || "11.0",
          lang: merged["lang_val"] || "en-GB",
          fareast_lang: merged["lang_eastasia"] || "en-US",
        }
      end

      # Collect all referenced fonts and generate @font-face declarations.
      def generate_font_faces
        faces = referenced_fonts.filter_map { |font| font_face_for(font) }
        "/* Font Definitions */\n#{faces.join("\n")}" unless faces.empty?
      end

      # Every font named by a style or by the resolved defaults.
      def referenced_fonts
        fonts = Set.new
        collect_fonts_from_styles(@para_styles, fonts)
        collect_fonts_from_styles(@char_styles, fonts)
        fonts << @defaults[:ascii_font] if @defaults[:ascii_font]
        fonts
      end

      # Library declaration for a known font, a generic one otherwise.
      def font_face_for(font)
        return if font.nil? || font.empty?

        FONT_FACE_LIBRARY.fetch(font) { generic_font_face(font) }.strip
      end

      def collect_fonts_from_styles(styles, fonts)
        styles.each_value do |style|
          run_props = style["run_properties"] || {}
          font_hash = run_props["fonts"] || {}
          font_hash.each_value { |f| fonts << f if f }
        end
      end

      def generic_font_face(font)
        <<~CSS.strip
          @font-face {
            font-family: "#{font}";
            mso-font-charset: 0;
            mso-font-pitch: variable;
          }
        CSS
      end

      # Generate all style rules (paragraph, heading, character).
      def generate_all_styles
        parts = named_paragraph_style_rules
        parts.concat(remaining_paragraph_style_rules)
        parts << generate_generic_p
        parts << generate_hyperlink_styles
        @char_styles.each { |name, style| parts << generate_character_style(name, style) }
        parts << generate_mso_chp_default

        parts.compact.join("\n\n")
      end

      # Normal, h1-h6, TOC1-9, then the ISO paragraph styles.
      def named_paragraph_style_rules
        parts = normal_and_heading_rules
        parts.concat(toc_rules)
        parts.concat(iso_paragraph_rules)
        parts
      end

      def normal_and_heading_rules
        parts = []
        normal = @para_styles["Normal"]
        parts << generate_mso_normal(normal) if normal
        (1..6).each do |level|
          style = @para_styles["Heading#{level}"]
          parts << generate_heading(level, style, "Heading#{level}") if style
        end
        parts
      end

      def toc_rules
        (1..9).filter_map do |level|
          style = @para_styles["TOC#{level}"]
          generate_toc_style(level, style, "TOC#{level}") if style
        end
      end

      def iso_paragraph_rules
        ISO_PARAGRAPH_STYLES.filter_map do |name|
          style = @para_styles[name]
          generate_paragraph_style(name, style) if style
        end
      end

      # Paragraph styles no earlier group emitted, in configuration order.
      def remaining_paragraph_style_rules
        @para_styles.filter_map do |name, style|
          next if NAMED_PARAGRAPH_STYLES.include?(name)

          generate_paragraph_style(name, style)
        end
      end

      def generate_mso_normal(style)
        props = build_css_properties(style)
        <<~CSS
          p.MsoNormal, li.MsoNormal, div.MsoNormal {
          #{props}
          }
        CSS
      end

      def generate_heading(level, style, _key)
        css_props = build_css_properties(style)
        # Heading styles use h1-h6 tag selectors
        <<~CSS
          h#{level} {
          #{css_props}
          }
        CSS
      end

      def generate_toc_style(level, style, _key)
        css_props = build_css_properties(style)
        <<~CSS
          p.MsoToc#{level}, li.MsoToc#{level}, div.MsoToc#{level} {
          #{css_props}
          }
        CSS
      end

      def generate_paragraph_style(name, style)
        css_props = build_css_properties(style)
        <<~CSS
          p.#{name}, li.#{name}, div.#{name} {
          #{css_props}
          }
        CSS
      end

      def generate_character_style(name, style)
        css_props = build_char_css_properties(style)
        return nil if css_props.strip.empty?

        <<~CSS
          span.#{name} {
          #{css_props}
          }
        CSS
      end

      # Build CSS properties string for a paragraph style: style
      # metadata, then paragraph properties, then run properties, each
      # group emitting its declarations in Word's order.
      def build_css_properties(style)
        para_props = style["paragraph_properties"] || {}
        run_props = style["run_properties"] || {}

        (style_meta_lines(style) + paragraph_css_lines(para_props) + run_css_lines(run_props)).join("\n")
      end

      def style_meta_lines(style)
        lines = ["  mso-style-unhide: no;"]
        STYLE_META_DECLARATIONS.each do |key, declaration|
          value = style[key]
          lines << declaration.call(value) if value
        end
        lines
      end

      def paragraph_css_lines(para_props)
        lines = margin_lines(para_props)
        lines.concat(alignment_lines(para_props))
        lines.concat(line_height_lines(para_props["spacing"] || {}))
        lines.concat(pagination_lines(para_props))
        lines.concat(tab_stop_lines(para_props))
        lines.concat(border_lines(para_props))
        lines
      end

      def run_css_lines(run_props)
        lines = run_font_lines(run_props)
        lines.concat(run_emphasis_lines(run_props))
        lines.concat(fareast_font_lines(run_props))
        lines.concat(bidi_font_lines(run_props))
        lines.concat(language_lines(run_props))
        lines
      end

      # -- paragraph property lines --

      # Margins, then indent overrides, then the text indent.
      def margin_lines(para_props)
        spacing = para_props["spacing"] || {}
        lines = [
          "  margin-top: #{spacing['before'] ? pt_value(spacing['before']) : '0cm'};",
          "  margin-right: 0cm;",
          "  margin-bottom: #{pt_value(spacing['after'] || @normal_spacing_after)};",
          "  margin-left: 0cm;",
        ]
        lines.concat(indent_lines(para_props["indent"] || {}))
        lines
      end

      def indent_lines(indent)
        lines = []
        if non_zero?(indent["left"])
          lines << "  margin-left: #{cm_value(indent['left'])};"
        end
        if non_zero?(indent["right"])
          lines << "  margin-right: #{cm_value(indent['right'])};"
        end
        lines.concat(text_indent_lines(indent))
        lines
      end

      # A hanging indent wins over a first-line indent; "0.0" values
      # are ignored, and a present-but-zero hanging emits nothing.
      def text_indent_lines(indent)
        hanging = indent["hanging"]
        return ["  text-indent: -#{cm_value(hanging)};"] if non_zero?(hanging)

        first_line = indent["firstLine"]
        return ["  text-indent: #{cm_value(first_line)};"] if non_zero?(first_line)
        return [] if hanging

        ["  text-indent: 0cm;"]
      end

      def non_zero?(value)
        value && value != "0.0"
      end

      def alignment_lines(para_props)
        alignment = para_props["alignment"]
        return [] unless alignment

        ["  text-align: #{ALIGNMENT_KEYWORDS.fetch(alignment, alignment)};"]
      end

      def line_height_lines(spacing)
        line = spacing["line"]
        return [] unless line

        lines = ["  line-height: #{pt_value(line)};"]
        lines << "  mso-line-height-rule: exactly;" if spacing["line_rule"] == "exact"
        lines
      end

      def pagination_lines(para_props)
        lines = ["  mso-pagination: widow-orphan;"]
        lines << "  page-break-after: avoid;" if para_props["keep_next"]
        lines << "  page-break-before: always;" if para_props["page_break_before"]
        outline = para_props["outline_level"]
        lines << "  mso-outline-level: #{outline.to_i + 1};" if outline
        lines
      end

      def tab_stop_lines(para_props)
        tabs = para_props["tabs"]
        return [] if tabs.nil? || tabs.empty?

        ["  tab-stops: #{tabs.map { |tab| tab_stop_declaration(tab) }.join(' ')};"]
      end

      def tab_stop_declaration(tab)
        pos = cm_value(tab["position"])
        case tab["type"]
        when "right" then "right #{pos}"
        when "center" then "center #{pos}"
        when "clear" then "clear #{pos}"
        else pos
        end
      end

      def border_lines(para_props)
        borders = para_props["borders"]
        return [] if borders.nil? || borders.empty?

        borders.flat_map { |border| border_declarations(border) }
      end

      def border_declarations(border)
        side = border["type"]
        declarations = ["  border-#{side}: #{border_value(border)};"]
        if border["color"] && border["sz"]
          declarations << "  mso-border-#{side}-alt: solid ##{border['color']} #{pt_value(border['sz'])};"
        end
        declarations << "  padding: #{pt_value(border['space'])};" if border["space"]
        declarations
      end

      def border_value(border)
        value = border["val"].to_s
        value += " ##{border['color']}" if border["color"]
        value += " #{pt_value(border['sz'])}" if border["sz"]
        value
      end

      # -- run property lines --

      def run_font_lines(run_props)
        font_size = run_props["font_size"] || @defaults[:font_size]
        lines = ["  font-size: #{pt_value(font_size)};"]
        ascii = ascii_font(run_props)
        lines << "  font-family: \"#{ascii}\", serif;" if ascii
        lines
      end

      # The style's Latin font, falling back to the resolved default.
      def ascii_font(run_props)
        (run_props["fonts"] || {})["ascii"] || @defaults[:ascii_font]
      end

      def run_emphasis_lines(run_props)
        [
          ("  font-weight: bold;" if run_props["bold"]),
          ("  font-style: italic;" if run_props["italic"]),
          ("  text-decoration: underline;" if run_props["underline"]),
          ("  color: ##{run_props['color']};" if run_props["color"]),
        ].compact
      end

      # An East Asian font, or SimSun when the Latin font is Cambria.
      def fareast_font_lines(run_props)
        fareast = (run_props["fonts"] || {})["eastAsia"]
        return ["  mso-fareast-font-family: \"#{fareast}\", serif;"] if fareast
        return ["  mso-fareast-font-family: \"SimSun\", serif;"] if ascii_font(run_props) == "Cambria"

        []
      end

      # A complex-script font, falling back to the Latin font.
      def bidi_font_lines(run_props)
        bidi = (run_props["fonts"] || {})["cs"] || ascii_font(run_props)
        return [] unless bidi

        ["  mso-bidi-font-family: \"#{bidi}\", serif;"]
      end

      def language_lines(run_props)
        lines = ["  mso-ansi-language: #{run_props['lang_val'] || @defaults[:lang]};"]
        fareast_lang = run_props["lang_eastasia"]
        lines << "  mso-fareast-language: #{lang_code(fareast_lang)};" if fareast_lang
        lines
      end

      # Build CSS properties for character styles.
      def build_char_css_properties(style)
        run_props = style["run_properties"] || {}

        (char_style_meta_lines(style) + char_font_size_lines(run_props) +
         char_font_family_lines(run_props) + char_emphasis_lines(run_props) +
         char_language_lines(run_props)).join("\n")
      end

      def char_style_meta_lines(style)
        CHAR_STYLE_META_DECLARATIONS.filter_map do |key, declaration|
          value = style[key]
          declaration.call(value) if value
        end
      end

      def char_font_size_lines(run_props)
        font_size = run_props["font_size"]
        return [] unless font_size

        lines = ["  mso-ansi-font-size: #{pt_value(font_size)};"]
        lines << "  mso-bidi-font-size: #{pt_value(font_size)};" if run_props["font_size_cs"]
        lines
      end

      def char_font_family_lines(run_props)
        fonts = run_props["fonts"] || {}
        lines = char_ascii_font_lines(fonts["ascii"])
        lines << "  mso-fareast-font-family: \"#{fonts['eastAsia']}\", serif;" if fonts["eastAsia"]
        lines << "  mso-hansi-font-family: \"#{fonts['hAnsi']}\", serif;" if fonts["hAnsi"]
        lines << "  mso-bidi-font-family: \"#{fonts['cs']}\";" if fonts["cs"]
        lines
      end

      def char_ascii_font_lines(ascii)
        return [] unless ascii

        ["  font-family: \"#{ascii}\", serif;", "  mso-ascii-font-family: #{ascii};"]
      end

      def char_emphasis_lines(run_props)
        lines = []
        if run_props["bold"]
          lines << "  font-weight: bold;"
          lines << "  mso-bidi-font-weight: normal;"
        end
        lines << "  font-style: italic;" if run_props["italic"]
        lines.concat(char_color_lines(run_props))
        lines
      end

      def char_color_lines(run_props)
        [
          ("  color: ##{run_props['color']};" if run_props["color"]),
          ("  text-decoration: underline;" if run_props["underline"]),
        ].compact
      end

      def char_language_lines(run_props)
        lang = run_props["lang_val"] || @defaults[:lang]
        return [] unless lang

        ["  mso-ansi-language: #{lang};"]
      end

      def generate_generic_p
        <<~CSS
          p {
            mso-style-noshow: yes;
            mso-style-priority: 99;
            mso-margin-top-alt: auto;
            margin-right: 0cm;
            mso-margin-bottom-alt: auto;
            mso-pagination: widow-orphan;
            font-size: #{pt_value(@defaults[:font_size])};
            font-family: "#{@defaults[:ascii_font]}", serif;
            mso-ansi-language: #{@defaults[:lang]};
          }
        CSS
      end

      def generate_hyperlink_styles
        <<~CSS
          a:link, span.MsoHyperlink {
            mso-style-priority: 99;
            mso-style-unhide: no;
            mso-style-parent: "";
            color: blue;
            text-decoration: underline;
            text-underline: single;
          }

          a:visited, span.MsoHyperlinkFollowed {
            mso-style-noshow: yes;
            mso-style-priority: 99;
            color: #954F72;
            text-decoration: underline;
            text-underline: single;
          }
        CSS
      end

      def generate_mso_chp_default
        <<~CSS
          .MsoChpDefault {
            mso-style-type: export-only;
            mso-default-props: yes;
            font-family: "#{@defaults[:ascii_font]}", serif;
            font-size: 10pt;
            mso-ascii-font-family: "#{@defaults[:ascii_font]}", serif;
            mso-fareast-font-family: "SimSun", serif;
            mso-hansi-font-family: "#{@defaults[:ascii_font]}", serif;
          }
        CSS
      end

      def generate_mso_normal_table
        <<~CSS
          table.MsoNormalTable {
            mso-style-name: "Table Normal";
            mso-tstyle-rowband-size: 0;
            mso-tstyle-colband-size: 0;
            mso-style-noshow: yes;
            mso-style-priority: 99;
            mso-style-parent: "";
            mso-padding-alt: 0cm 5.4pt 0cm 5.4pt;
            mso-para-margin: 0cm;
            mso-para-margin-bottom: 0.0001pt;
            mso-pagination: widow-orphan;
            font-size: 10pt;
            font-family: "#{@defaults[:ascii_font]}", serif;
          }
        CSS
      end

      # Generate @page section definitions.
      def generate_page_section
        <<~CSS
          /* Page Definitions */
          @page {
            mso-mirror-margins: yes;
            mso-footnote-separator: url(cid:header.html) fs;
            mso-footnote-continuation-separator: url(cid:header.html) fcs;
            mso-endnote-separator: url(cid:header.html) es;
            mso-endnote-continuation-separator: url(cid:header.html) ecs;
            mso-facing-pages: yes;
          }
          @page WordSection1 {
            size: 595.3pt 841.9pt;
            margin: 39.7pt 36.85pt 14.2pt 42.55pt;
            mso-header-margin: 35.45pt;
            mso-footer-margin: 0cm;
            mso-gutter-margin: 1cm;
            mso-even-header: url(cid:header.html) eha;
            mso-even-footer: url(cid:header.html) efa;
            mso-footer: url(cid:header.html) fa;
            mso-paper-source: 0;
          }
          div.WordSection1 {
            page: WordSection1;
          }
        CSS
      end

      # Generate @list definitions from numbering.yml.
      def generate_list_section
        return "" unless @numbering

        definitions = @numbering["definitions"] || []
        @numbering["instances"] || []

        return "" if definitions.empty?

        parts = []
        definitions.each_with_index do |defn, idx|
          parts << generate_list_definition(idx, defn)
        end

        parts.join("\n")
      end

      def generate_list_definition(idx, defn)
        parts = ["@list l#{idx} {"]
        (defn["levels"] || []).each do |level|
          parts.concat(list_level_lines(idx, level))
        end
        parts << "}"
        parts.join("\n")
      end

      def list_level_lines(idx, level)
        level_num = level["ilvl"].to_i
        lines = ["  @list l#{idx}:level#{level_num + 1} {"]
        lines.concat(list_level_format_lines(level))
        lines.concat(list_level_indent_lines(level["paragraph_properties"] || {}))
        lines << "  }"
        lines
      end

      def list_level_format_lines(level)
        lines = []
        format_declaration = LIST_LEVEL_FORMATS[level["format"]]
        lines << "    #{format_declaration}" if format_declaration
        lines << "    mso-level-text: \"#{level['text']}\";" if level["text"]
        lines
      end

      def list_level_indent_lines(para_props)
        indent = para_props["indent"] || {}
        lines = []
        lines << "    margin-left: #{cm_value(indent['left'])};" if indent["left"]
        lines << "    text-indent: -#{cm_value(indent['hanging'])};" if indent["hanging"]
        lines
      end

      def generate_list_containers
        lines = (1..9).map do |n|
          <<~CSS
            div.ListContLevel#{n} {
              mso-style-priority: 34;
              margin-left: #{n * 18}pt;
              margin-right: 0cm;
            }
          CSS
        end
        lines.join("\n")
      end

      def generate_ol_ul
        <<~CSS
          ol {
            margin-bottom: 0cm;
            margin-left: 18pt;
          }

          ul {
            margin-bottom: 0cm;
            margin-left: 18pt;
          }
        CSS
      end

      # Format a value as points (e.g., "11.0" → "11pt")
      def pt_value(val)
        return "0pt" unless val

        v = val.to_f
        v == v.to_i ? "#{v.to_i}pt" : "#{v}pt"
      end

      # Format a value as centimeters (e.g., "0.71" → "0.71cm")
      def cm_value(val)
        return "0cm" unless val

        v = val.to_f
        v == v.to_i ? "#{v.to_i}cm" : "#{v}cm"
      end

      # Convert language code: "ja-JP" → "JA", "en-GB" stays "EN-GB"
      def lang_code(lang)
        return lang unless lang

        case lang
        when "ja-JP" then "JA"
        when "zh-CN" then "ZH-CN"
        else lang.upcase
        end
      end
    end
  end
end
