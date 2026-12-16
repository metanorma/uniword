# frozen_string_literal: true

module Uniword
  module Themes
    # Transforms between FriendlyTheme and WordTheme models.
    #
    # This transformation is bidirectional:
    # - to_word: Themes::Theme → Drawingml::Theme (for document generation)
    # - from_word: Drawingml::Theme → Themes::Theme (for extraction/editing)
    #
    # Architecture:
    # - Stateless transformation (no instance state)
    # - Follows Transformation pattern from lutaml-model
    # - Separates concerns: models own serialization, this class owns conversion
    #
    # @example Convert friendly theme to Word theme
    #   transformation = ThemeTransformation.new
    #   word_theme = transformation.to_word(friendly_theme)
    #
    # @example Extract friendly theme from Word theme
    #   friendly = transformation.from_word(word_theme)
    #
    # @example Full roundtrip
    #   word_theme = transformation.to_word(friendly)
    #   extracted = transformation.from_word(word_theme)
    #   friendly.to_yaml == extracted.to_yaml  # => true (semantically)
    class ThemeTransformation
      # Standard color keys in a theme
      COLOR_KEYS = %i[dk1 lt1 dk2 lt2 accent1 accent2 accent3 accent4 accent5 accent6 hlink
                      fol_hlink].freeze

      # Path to the bundled default Office theme XML.
      OFFICE_THEME_PATH = File.expand_path(
        "../../../data/themes/office_theme.xml", __dir__
      ).freeze

      # Transform friendly theme to Word theme
      #
      # @param friendly_theme [Themes::Theme] The friendly theme
      # @return [Drawingml::Theme] The Word theme (OOXML model)
      def to_word(friendly_theme)
        Drawingml::Theme.new(
          name: friendly_theme.name,
          theme_elements: build_theme_elements(friendly_theme),
        )
      end

      # Transform Word theme to friendly theme
      #
      # @param word_theme [Drawingml::Theme] The Word theme (OOXML model)
      # @return [Themes::Theme] The friendly theme
      def from_word(word_theme)
        Theme.new(
          name: word_theme.name,
          color_scheme: extract_color_scheme(word_theme),
          font_scheme: extract_font_scheme(word_theme),
        )
      end

      # Build OOXML ColorScheme from friendly color scheme.
      #
      # Public converter, used by partial theme edits (Design → Colors
      # style scheme swaps that keep fonts and formats untouched).
      #
      # @param friendly_colors [Themes::ColorScheme, nil] Friendly color scheme
      # @return [Drawingml::ColorScheme, nil] OOXML color scheme
      def build_color_scheme(friendly_colors)
        return nil unless friendly_colors

        Drawingml::ColorScheme.new(
          name: friendly_colors.name,
          **color_reference_attributes(friendly_colors),
        )
      end

      def color_reference_attributes(friendly_colors)
        Drawingml::ColorScheme::COLOR_CLASSES.to_h do |key, klass|
          [key, build_color_reference(friendly_colors[key], klass)]
        end
      end

      # Build OOXML FontScheme from friendly font scheme.
      #
      # Public converter, used by partial theme edits (Design → Fonts
      # style scheme swaps that keep colors and formats untouched).
      #
      # @param friendly_fonts [Themes::FontScheme, nil] Friendly font scheme
      # @return [Drawingml::FontScheme, nil] OOXML font scheme
      def build_font_scheme(friendly_fonts)
        return nil unless friendly_fonts

        Drawingml::FontScheme.new(
          name: friendly_fonts.name,
          major_font_obj: build_major_font(friendly_fonts),
          minor_font_obj: build_minor_font(friendly_fonts),
        )
      end

      # A fresh parse of the bundled default Office theme.
      #
      # Each call re-parses the bundled XML so every returned theme (and
      # its elements) is independent — callers may mutate it freely.
      #
      # @return [Drawingml::Theme] Default Office theme
      def default_office_theme
        Drawingml::Theme.from_xml(File.read(OFFICE_THEME_PATH))
      end

      private

      def default_format_scheme
        @default_format_scheme ||=
          default_office_theme.theme_elements.fmt_scheme
      end

      # Build OOXML ThemeElements from friendly theme
      #
      # @param friendly [Themes::Theme] Friendly theme
      # @return [Drawingml::ThemeElements] OOXML theme elements
      def build_theme_elements(friendly)
        return nil unless friendly

        Drawingml::ThemeElements.new(
          clr_scheme: build_color_scheme(friendly.color_scheme),
          font_scheme: build_font_scheme(friendly.font_scheme),
          fmt_scheme: default_format_scheme,
        )
      end

      # Build OOXML color reference from hex value
      #
      # Creates the appropriate color type (Dk1Color, Lt1Color, etc.)
      # with srgb_clr attribute set
      #
      # @param hex [String, nil] Hex color value (e.g., "F81B02")
      # @param color_class [Class] The specific color class (Dk1Color, Lt1Color, etc.)
      # @return [Object, nil] Color reference object
      def build_color_reference(hex, color_class)
        return nil unless hex

        # Create the color type and use the rgb= helper from ThemeColorBase
        color_class.new.tap { |c| c.rgb = hex }
      end

      # Build OOXML MajorFont from friendly font scheme
      #
      # @param friendly [Themes::FontScheme] Friendly font scheme
      # @return [Drawingml::MajorFont] OOXML major font
      def build_major_font(friendly)
        script_fonts = build_script_fonts(friendly.per_script)
        Drawingml::MajorFont.new(
          latin: Drawingml::LatinFont.new(typeface: friendly.major_font || ""),
          ea: Drawingml::EaFont.new(typeface: friendly.major_east_asian || ""),
          cs: Drawingml::CsFont.new(typeface: friendly.major_complex_script || ""),
          fonts: script_fonts,
        )
      end

      # Build OOXML MinorFont from friendly font scheme
      #
      # @param friendly [Themes::FontScheme] Friendly font scheme
      # @return [Drawingml::MinorFont] OOXML minor font
      def build_minor_font(friendly)
        script_fonts = build_script_fonts(friendly.per_script)
        Drawingml::MinorFont.new(
          latin: Drawingml::LatinFont.new(typeface: friendly.minor_font || ""),
          ea: Drawingml::EaFont.new(typeface: friendly.minor_east_asian || ""),
          cs: Drawingml::CsFont.new(typeface: friendly.minor_complex_script || ""),
          fonts: script_fonts,
        )
      end

      # Build ScriptFont entries from per_script hash
      #
      # @param per_script [Hash, nil] Script code → typeface mapping
      # @return [Array<Drawingml::ScriptFont>] Script font entries
      def build_script_fonts(per_script)
        return [] unless per_script.is_a?(Hash)

        per_script.map do |script, typeface|
          Drawingml::ScriptFont.new(script: script, typeface: typeface)
        end
      end

      # Extract friendly color scheme from Word theme
      #
      # @param word_theme [Drawingml::Theme] Word theme
      # @return [Themes::ColorScheme, nil] Friendly color scheme
      def extract_color_scheme(word_theme)
        word_colors = word_theme.theme_elements&.clr_scheme
        return nil unless word_colors

        ColorScheme.new(
          name: word_colors.name,
          colors: extract_color_map(word_colors),
        )
      end

      def extract_color_map(word_colors)
        COLOR_KEYS.each_with_object({}) do |key, colors|
          color_ref = word_colors.color_by_name(key)
          colors[key] = extract_hex_color(color_ref) if color_ref
        end
      end

      # Extract hex color from OOXML color reference
      #
      # @param color_ref [Object] OOXML color reference (Dk1Color, etc.)
      # @return [String, nil] Hex color value
      def extract_hex_color(color_ref)
        return nil unless color_ref.is_a?(Drawingml::ThemeColorBase)

        if color_ref.srgb_clr
          color_ref.srgb_clr.val
        elsif color_ref.sys_clr
          color_ref.sys_clr.val
        end
      end

      # Extract friendly font scheme from Word theme
      #
      # @param word_theme [Drawingml::Theme] Word theme
      # @return [Themes::FontScheme, nil] Friendly font scheme
      def extract_font_scheme(word_theme)
        word_fonts = word_theme.theme_elements&.font_scheme
        return nil unless word_fonts

        FontScheme.new(
          name: word_fonts.name,
          **font_scheme_attributes(word_fonts),
        )
      end

      def font_scheme_attributes(word_fonts)
        major = word_fonts.major_font_obj
        minor = word_fonts.minor_font_obj
        {
          major_font: font_typeface(major, :latin),
          minor_font: font_typeface(minor, :latin),
          major_east_asian: font_typeface(major, :ea),
          major_complex_script: font_typeface(major, :cs),
          minor_east_asian: font_typeface(minor, :ea),
          minor_complex_script: font_typeface(minor, :cs),
        }
      end

      def font_typeface(font, part)
        return nil unless font

        font.method(part).call&.typeface
      end
    end
  end
end
