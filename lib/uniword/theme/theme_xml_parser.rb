# frozen_string_literal: true

module Uniword
  module Themes
    # Parses theme XML files into Theme models
    #
    # Handles parsing of theme1.xml files from .thmx packages,
    # extracting color schemes, font schemes, and format schemes.
    #
    # @example Parse a theme XML file
    #   parser = ThemeXmlParser.new
    #   theme = parser.parse(theme_xml_content)
    #   puts theme.name
    #   puts theme.color_scheme.colors[:accent1]
    class ThemeXmlParser
      # DrawingML namespace used in theme XML
      THEME_NS = {
        "a" => "http://schemas.openxmlformats.org/drawingml/2006/main",
      }.freeze

      # Color class name per theme color name (unknown names fall back to Dk1).
      COLOR_CLASS_NAMES = {
        "dk1" => "Dk1Color",
        "lt1" => "Lt1Color",
        "dk2" => "Dk2Color",
        "lt2" => "Lt2Color",
        "accent1" => "Accent1Color",
        "accent2" => "Accent2Color",
        "accent3" => "Accent3Color",
        "accent4" => "Accent4Color",
        "accent5" => "Accent5Color",
        "accent6" => "Accent6Color",
        "hlink" => "HlinkColor",
        "folHlink" => "FolHlinkColor",
      }.freeze

      # Preset color names to RGB hex.
      PRESET_COLORS = {
        "black" => "000000",
        "white" => "FFFFFF",
        "red" => "FF0000",
        "green" => "00FF00",
        "blue" => "0000FF",
        "yellow" => "FFFF00",
        "magenta" => "FF00FF",
        "cyan" => "00FFFF",
      }.freeze

      # Parse theme1.xml into Theme model
      #
      # @param xml [String] Theme XML content
      # @return [Theme] Parsed theme
      # @raise [ArgumentError] if XML is invalid or missing theme element
      def parse(xml)
        doc = Moxml.parse(xml)
        theme_node = doc.at_xpath("//a:theme", THEME_NS)
        raise ArgumentError, "Invalid theme XML: missing theme element" unless theme_node

        theme = build_theme(theme_node)
        attach_color_scheme(theme, doc)
        attach_font_scheme(theme, doc)
        theme
      end

      def build_theme(theme_node)
        theme = ::Uniword::Drawingml::Theme.new
        theme.name = theme_node["name"] || "Untitled Theme"
        theme.theme_elements ||= ::Uniword::Drawingml::ThemeElements.new
        theme
      end

      def attach_color_scheme(theme, doc)
        node = doc.at_xpath("//a:themeElements/a:clrScheme", THEME_NS)
        return unless node

        theme.theme_elements.clr_scheme = parse_color_scheme(node)
      end

      def attach_font_scheme(theme, doc)
        node = doc.at_xpath("//a:themeElements/a:fontScheme", THEME_NS)
        return unless node

        theme.theme_elements.font_scheme = parse_font_scheme(node)
      end

      private

      # Parse color scheme from XML
      #
      # @param node [Moxml::Element] Color scheme node
      # @return [ColorScheme] Parsed color scheme
      def parse_color_scheme(node)
        scheme = ColorScheme.new
        scheme.name = node["name"] || "Color Scheme"
        ColorScheme::THEME_COLORS.each do |color_name|
          assign_theme_color(scheme, node, color_name)
        end
        scheme.sync_colors_hash
        scheme
      end

      def assign_theme_color(scheme, node, color_name)
        color_node = node.at_xpath("a:#{color_name}", THEME_NS)
        return unless color_node

        color_obj = extract_color_object(color_node, color_name)
        attr_name = color_name == "folHlink" ? :fol_hlink : color_name.to_sym
        scheme.assign_color_by_name(attr_name, color_obj)
      end

      # Extract color object with proper class
      def extract_color_object(node, color_name)
        color_class = color_class_for(color_name)
        srgb_node = node.at_xpath(".//a:srgbClr", THEME_NS)
        return srgb_color_object(color_class, srgb_node) if srgb_node

        sys_node = node.at_xpath(".//a:sysClr", THEME_NS)
        return sys_color_object(color_class, sys_node) if sys_node

        color_class.new
      end

      def color_class_for(color_name)
        ::Uniword.const_get(COLOR_CLASS_NAMES.fetch(color_name, "Dk1Color"))
      end

      def srgb_color_object(color_class, srgb_node)
        color_obj = color_class.new
        color_obj.srgb_clr = Uniword::SrgbColor.new(val: srgb_node["val"])
        color_obj.sys_clr = nil # Explicitly clear sys_clr
        color_obj
      end

      def sys_color_object(color_class, sys_node)
        color_obj = color_class.new
        color_obj.sys_clr = Uniword::SysColor.new(
          val: sys_node["val"],
          last_clr: sys_node["lastClr"],
        )
        color_obj.srgb_clr = nil # Explicitly clear srgb_clr
        color_obj
      end

      # Extract color value from color node
      #
      # Handles multiple color representation types:
      # - srgbClr: RGB color (most common)
      # - sysClr: System color with last known value
      # - schemeClr: Reference to another theme color
      # - prstClr: Preset color name
      #
      # @param node [Moxml::Element] Color node
      # @return [String, nil] RGB hex value (6 characters, no #)
      def extract_color_value(node)
        srgb_node = node.at_xpath(".//a:srgbClr", THEME_NS)
        return srgb_node["val"] if srgb_node

        sys_node = node.at_xpath(".//a:sysClr", THEME_NS)
        return sys_node["lastClr"] if sys_node

        prst_node = node.at_xpath(".//a:prstClr", THEME_NS)
        return convert_preset_color(prst_node["val"]) if prst_node

        nil
      end

      # Convert preset color name to RGB hex
      #
      # @param color_name [String] Preset color name
      # @return [String] RGB hex value
      def convert_preset_color(color_name)
        PRESET_COLORS[color_name.downcase] || "000000"
      end

      # Parse font scheme from XML
      #
      # @param node [Moxml::Element] Font scheme node
      # @return [FontScheme] Parsed font scheme
      def parse_font_scheme(node)
        scheme = FontScheme.new
        scheme.name = node["name"] || "Font Scheme"
        major = node.at_xpath("a:majorFont", THEME_NS)
        scheme.major_font_obj = parse_font_container(major, :major) if major
        minor = node.at_xpath("a:minorFont", THEME_NS)
        scheme.minor_font_obj = parse_font_container(minor, :minor) if minor
        scheme
      end

      # Parse major or minor font container
      def parse_font_container(node, type)
        container = type == :major ? Uniword::MajorFont.new : Uniword::MinorFont.new
        latin = parse_latin_font(node)
        container.latin = latin if latin
        ea = parse_ea_font(node)
        container.ea = ea if ea
        cs = parse_cs_font(node)
        container.cs = cs if cs
        container.fonts = parse_script_fonts(node)
        container
      end

      def parse_latin_font(node)
        latin_node = node.at_xpath("a:latin", THEME_NS)
        return nil unless latin_node

        Uniword::LatinFont.new(
          typeface: latin_node["typeface"] || "",
          panose: latin_node["panose"],
        )
      end

      def parse_ea_font(node)
        ea_node = node.at_xpath("a:ea", THEME_NS)
        return nil unless ea_node

        Uniword::EaFont.new(typeface: ea_node["typeface"] || "")
      end

      def parse_cs_font(node)
        cs_node = node.at_xpath("a:cs", THEME_NS)
        return nil unless cs_node

        Uniword::CsFont.new(typeface: cs_node["typeface"] || "")
      end

      def parse_script_fonts(node)
        node.xpath("a:font", THEME_NS).map do |font_node|
          Uniword::ScriptFont.new(
            script: font_node["script"] || "",
            typeface: font_node["typeface"] || "",
          )
        end
      end
    end
  end
end
