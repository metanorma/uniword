# frozen_string_literal: true

module Uniword
  module Mhtml
    # Handles Word CSS stylesheet generation.
    #
    # Responsibility: Provide Word-compatible CSS styles for MHTML documents.
    # This includes default Word styles and custom style generation.
    #
    # @example Load default CSS
    #   css = WordCss.default_css
    #
    # @example Generate custom CSS
    #   css = WordCss.generate_style_css(styles_config)
    class WordCss
      # Get the default Word CSS stylesheet.
      #
      # @return [String] The default CSS content
      def self.default_css
        css_path = File.join(__dir__, "wordstyle.css")
        if File.exist?(css_path)
          File.read(css_path, encoding: "UTF-8")
        else
          # Fallback to basic CSS if file doesn't exist
          basic_css
        end
      end

      # Generate CSS for custom styles.
      #
      # @param styles_config [StylesConfiguration] The styles configuration
      # @return [String] The generated CSS
      def self.generate_style_css(styles_config)
        return "" unless styles_config

        css_rules = styles_config.styles.map do |style|
          build_style_rule(style)
        end

        css_rules.compact.join("\n")
      end

      # Generate CSS for list numbering.
      #
      # @param numbering_config [NumberingConfiguration] The numbering configuration
      # @return [String] The generated list CSS
      def self.generate_list_css(numbering_config)
        return "" unless numbering_config

        css_rules = numbering_config.instances.map do |instance|
          build_list_rule(instance)
        end

        css_rules.compact.join("\n")
      end

      # Generate CSS for document sections with page layout.
      #
      # @param sections [Array<Section>] The document sections
      # @return [String] The generated section CSS
      def self.generate_section_css(sections)
        return "" unless sections && !sections.empty?

        css_rules = []

        sections.each_with_index do |section, index|
          section_name = "Section#{index + 1}"
          css_rules << build_page_rule(section, section_name)
          css_rules << build_section_div_rule(section_name)
        end

        css_rules.compact.join("\n")
      end

      # Build @page CSS rule for a section.
      #
      # @param section [Section] The section
      # @param section_name [String] The section name
      # @return [String, nil] The CSS @page rule
      def self.build_page_rule(section, section_name)
        properties = section&.properties
        return nil unless properties

        rules = page_size_rules(properties) + margin_rules(properties)
        "@page #{section_name} {\n  #{rules.join(";\n  ")};\n}"
      end

      def self.page_size_rules(properties)
        width = properties.page_width
        height = properties.page_height
        return ["size: 8.5in 11in"] unless width && height

        [
          "size: #{CssNumberFormatter.twips_to_in(width, precision: 1)} " \
          "#{CssNumberFormatter.twips_to_in(height, precision: 1)}",
        ]
      end

      def self.margin_rules(properties)
        rules = []
        add_margin_rule(rules, "margin-top", properties.margin_top)
        add_margin_rule(rules, "margin-bottom", properties.margin_bottom)
        add_margin_rule(rules, "margin-left", properties.margin_left)
        add_margin_rule(rules, "margin-right", properties.margin_right)
        add_margin_rule(rules, "mso-header-margin", properties.header_margin)
        add_margin_rule(rules, "mso-footer-margin", properties.footer_margin)
        rules
      end

      def self.add_margin_rule(rules, name, value)
        return unless value

        rules << "#{name}: #{CssNumberFormatter.twips_to_in(value)}"
      end

      # Build div.Section CSS rule.
      #
      # @param section_name [String] The section name
      # @return [String] The CSS div rule
      def self.build_section_div_rule(section_name)
        "div.Word#{section_name} {\n  page: #{section_name};\n}"
      end

      # Build a CSS rule for a style.
      #
      # @param style [Wordprocessingml::Style] The style
      # @return [String, nil] The CSS rule or nil
      def self.build_style_rule(style)
        return nil unless style

        # w:styleId is optional in the schema, and without it there is no
        # class selector to hang the rule on.
        style_id = style.id
        return nil if style_id.nil? || style_id.empty?

        properties = style_properties(style)
        return nil if properties.empty?

        ".#{style_id} {\n  #{properties.join(";\n  ")};\n}"
      end

      def self.style_properties(style)
        font_properties(style) + paragraph_properties(style)
      end

      def self.font_properties(style)
        properties = []
        font_family = style.font_family
        properties << "font-family: '#{font_family}'" if font_family
        properties << "font-size: #{formatted_size(style)}" if style.font_size
        properties << "font-weight: bold" if style.bold
        properties << "font-style: italic" if style.italic
        properties
      end

      def self.formatted_size(style)
        CssNumberFormatter.format_font_size(style.font_size, precision: 1)
      end

      def self.paragraph_properties(style)
        alignment = style.alignment&.value
        return [] unless alignment

        ["text-align: #{alignment}"]
      end

      # Build a CSS rule for list numbering.
      #
      # @param instance [NumberingInstance] The numbering instance
      # @return [String, nil] The CSS rule or nil
      def self.build_list_rule(instance)
        return nil unless instance

        # Generate @list rule for Word
        "@list l#{instance.num_id} {\n  mso-list-id: #{instance.num_id};\n}"
      end

      # Get basic fallback CSS.
      #
      # @return [String] Basic CSS styles
      def self.basic_css
        <<~CSS
          /* Basic Word styles */
          p.MsoNormal, li.MsoNormal, div.MsoNormal {
            margin: 0;
            margin-bottom: .0001pt;
            font-size: 11pt;
            font-family: "Calibri", sans-serif;
          }
          h1 {
            margin-top: 12pt;
            margin-bottom: 0;
            page-break-after: avoid;
            font-size: 16pt;
            font-family: "Calibri Light", sans-serif;
            font-weight: normal;
          }
          h2 {
            margin-top: 10pt;
            margin-bottom: 0;
            page-break-after: avoid;
            font-size: 13pt;
            font-family: "Calibri Light", sans-serif;
            font-weight: normal;
          }
          h3 {
            margin-top: 10pt;
            margin-bottom: 0;
            page-break-after: avoid;
            font-size: 12pt;
            font-family: "Calibri Light", sans-serif;
            font-weight: normal;
          }
          table.MsoNormalTable {
            font-size: 11pt;
            font-family: "Calibri", sans-serif;
          }
          a:link, span.MsoHyperlink {
            color: blue;
            text-decoration: underline;
          }
        CSS
      end
    end
  end
end
