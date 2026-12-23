# frozen_string_literal: true

module Uniword
  module Drawingml
    # Represents an sRGB color in DrawingML
    class SrgbColor < Lutaml::Model::Serializable
      attribute :val, :string

      xml do
        element "srgbClr"
        namespace Ooxml::Namespaces::DrawingML
        map_attribute "val", to: :val
      end
    end

    # Represents a system color in DrawingML
    class SysColor < Lutaml::Model::Serializable
      attribute :val, :string
      attribute :last_clr, :string

      xml do
        element "sysClr"
        namespace Ooxml::Namespaces::DrawingML
        map_attribute "val", to: :val
        map_attribute "lastClr", to: :last_clr
      end
    end

    # Base class for theme color elements
    class ThemeColorBase < Lutaml::Model::Serializable
      attribute :srgb_clr, SrgbColor
      attribute :sys_clr, SysColor

      # Get the effective color value
      def value
        @srgb_clr&.val || @sys_clr&.last_clr || "000000"
      end

      # Set RGB value
      def rgb=(val)
        @srgb_clr = SrgbColor.new(val: val)
        @sys_clr = nil
      end

      # Set system color
      def system_color=(type:, last_clr:)
        @sys_clr = SysColor.new(val: type, last_clr: last_clr)
        @srgb_clr = nil
      end
    end

    # Individual color element classes for each of the 12 theme colors
    class Dk1Color < ThemeColorBase
      xml do
        element "dk1"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Lt1Color < ThemeColorBase
      xml do
        element "lt1"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Dk2Color < ThemeColorBase
      xml do
        element "dk2"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Lt2Color < ThemeColorBase
      xml do
        element "lt2"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Accent1Color < ThemeColorBase
      xml do
        element "accent1"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Accent2Color < ThemeColorBase
      xml do
        element "accent2"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Accent3Color < ThemeColorBase
      xml do
        element "accent3"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Accent4Color < ThemeColorBase
      xml do
        element "accent4"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Accent5Color < ThemeColorBase
      xml do
        element "accent5"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class Accent6Color < ThemeColorBase
      xml do
        element "accent6"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class HlinkColor < ThemeColorBase
      xml do
        element "hlink"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    class FolHlinkColor < ThemeColorBase
      xml do
        element "folHlink"
        namespace Ooxml::Namespaces::DrawingML
        map_element "srgbClr", to: :srgb_clr
        map_element "sysClr", to: :sys_clr
      end
    end

    # Represents a color scheme from a Word document theme.
    #
    # Color schemes define the theme colors used throughout the document.
    # There are 12 standard theme colors in Office Open XML.
    #
    # @example Create a custom color scheme
    #   scheme = Uniword::ColorScheme.new
    #   scheme.colors[:accent1] = '0066CC'  # Corporate blue
    #   scheme.colors[:accent2] = 'FF6600'  # Corporate orange
    class ColorScheme < Lutaml::Model::Serializable
      # The twelve theme color slots: [hash key, attribute, color
      # class, default RGB], in schema order. folHlink's attribute is
      # fol_hlink.
      COLOR_SLOTS = [
        [:dk1, :dk1, Dk1Color, "000000"],
        [:lt1, :lt1, Lt1Color, "FFFFFF"],
        [:dk2, :dk2, Dk2Color, "44546A"],
        [:lt2, :lt2, Lt2Color, "E7E6E6"],
        [:accent1, :accent1, Accent1Color, "4472C4"],
        [:accent2, :accent2, Accent2Color, "ED7D31"],
        [:accent3, :accent3, Accent3Color, "A5A5A5"],
        [:accent4, :accent4, Accent4Color, "FFC000"],
        [:accent5, :accent5, Accent5Color, "5B9BD5"],
        [:accent6, :accent6, Accent6Color, "70AD47"],
        [:hlink, :hlink, HlinkColor, "0563C1"],
        [:folHlink, :fol_hlink, FolHlinkColor, "954F72"],
      ].freeze
      Ractor.make_shareable(COLOR_SLOTS)

      # Attribute readers keyed by both the schema hash key (folHlink)
      # and the attribute name (fol_hlink).
      COLOR_READERS = {
        dk1: lambda(&:dk1),
        lt1: lambda(&:lt1),
        dk2: lambda(&:dk2),
        lt2: lambda(&:lt2),
        accent1: lambda(&:accent1),
        accent2: lambda(&:accent2),
        accent3: lambda(&:accent3),
        accent4: lambda(&:accent4),
        accent5: lambda(&:accent5),
        accent6: lambda(&:accent6),
        hlink: lambda(&:hlink),
        folHlink: lambda(&:fol_hlink),
        fol_hlink: lambda(&:fol_hlink),
      }.freeze
      Ractor.make_shareable(COLOR_READERS)

      # Attribute writers keyed by attribute name.
      COLOR_WRITERS = {
        dk1: ->(scheme, color) { scheme.dk1 = color },
        lt1: ->(scheme, color) { scheme.lt1 = color },
        dk2: ->(scheme, color) { scheme.dk2 = color },
        lt2: ->(scheme, color) { scheme.lt2 = color },
        accent1: ->(scheme, color) { scheme.accent1 = color },
        accent2: ->(scheme, color) { scheme.accent2 = color },
        accent3: ->(scheme, color) { scheme.accent3 = color },
        accent4: ->(scheme, color) { scheme.accent4 = color },
        accent5: ->(scheme, color) { scheme.accent5 = color },
        accent6: ->(scheme, color) { scheme.accent6 = color },
        hlink: ->(scheme, color) { scheme.hlink = color },
        fol_hlink: ->(scheme, color) { scheme.fol_hlink = color },
      }.freeze
      Ractor.make_shareable(COLOR_WRITERS)

      # Color class per attribute name; unknown names fall back to Dk1.
      COLOR_CLASSES =
        COLOR_SLOTS.to_h { |_, attr, klass, _| [attr, klass] }.freeze
      # The 12 standard theme colors defined in OOXML
      THEME_COLORS = %w[
        dk1 lt1 dk2 lt2
        accent1 accent2 accent3 accent4 accent5 accent6
        hlink folHlink
      ].freeze

      # Color scheme name
      attribute :name, :string, default: -> { "Office" }

      # Individual color attributes for lutaml-model serialization
      attribute :dk1, Dk1Color
      attribute :lt1, Lt1Color
      attribute :dk2, Dk2Color
      attribute :lt2, Lt2Color
      attribute :accent1, Accent1Color
      attribute :accent2, Accent2Color
      attribute :accent3, Accent3Color
      attribute :accent4, Accent4Color
      attribute :accent5, Accent5Color
      attribute :accent6, Accent6Color
      attribute :hlink, HlinkColor
      attribute :fol_hlink, FolHlinkColor

      # OOXML namespace configuration
      xml do
        element "clrScheme"
        namespace Ooxml::Namespaces::DrawingML

        map_attribute "name", to: :name

        map_element "dk1", to: :dk1
        map_element "lt1", to: :lt1
        map_element "dk2", to: :dk2
        map_element "lt2", to: :lt2
        map_element "accent1", to: :accent1
        map_element "accent2", to: :accent2
        map_element "accent3", to: :accent3
        map_element "accent4", to: :accent4
        map_element "accent5", to: :accent5
        map_element "accent6", to: :accent6
        map_element "hlink", to: :hlink
        map_element "folHlink", to: :fol_hlink
      end

      # Hash-like proxy that delegates writes to the ColorScheme
      # This allows both `scheme[:accent1] = '0066CC'` and `scheme.colors[:accent1] = '0066CC'`
      # to work correctly
      class ColorSchemeHash
        def initialize(color_scheme)
          @color_scheme = color_scheme
        end

        def [](key)
          @color_scheme[key]
        end

        def []=(key, value)
          @color_scheme[key] = value
        end

        def to_h
          @color_scheme.all_colors
        end
      end

      # Getter for hash-like color access
      # Returns a proxy that delegates writes to the ColorScheme
      def colors
        @colors ||= ColorSchemeHash.new(self)
      end

      # Initialize color scheme
      #
      # @param attributes [Hash] Color scheme attributes
      def initialize(attributes = {})
        super
        @colors_hash = {}
        init_default_colors

        # Build hash interface
        sync_colors_hash
      end

      # Fresh slots get their schema default RGB; colors parsed from
      # XML keep whatever they carry.
      def init_default_colors
        init_document_colors
        init_accent_colors
        init_link_colors
      end

      def init_document_colors
        @dk1 ||= Dk1Color.new
        apply_default_rgb(@dk1, "000000")
        @lt1 ||= Lt1Color.new
        apply_default_rgb(@lt1, "FFFFFF")
        @dk2 ||= Dk2Color.new
        apply_default_rgb(@dk2, "44546A")
        @lt2 ||= Lt2Color.new
        apply_default_rgb(@lt2, "E7E6E6")
      end

      def init_accent_colors
        @accent1 ||= Accent1Color.new
        apply_default_rgb(@accent1, "4472C4")
        @accent2 ||= Accent2Color.new
        apply_default_rgb(@accent2, "ED7D31")
        @accent3 ||= Accent3Color.new
        apply_default_rgb(@accent3, "A5A5A5")
        @accent4 ||= Accent4Color.new
        apply_default_rgb(@accent4, "FFC000")
      end

      def init_link_colors
        @accent5 ||= Accent5Color.new
        apply_default_rgb(@accent5, "5B9BD5")
        @accent6 ||= Accent6Color.new
        apply_default_rgb(@accent6, "70AD47")
        @hlink ||= HlinkColor.new
        apply_default_rgb(@hlink, "0563C1")
        @fol_hlink ||= FolHlinkColor.new
        apply_default_rgb(@fol_hlink, "954F72")
      end

      def apply_default_rgb(color, rgb)
        return unless color.srgb_clr.nil? && color.sys_clr.nil?

        color.rgb = rgb
      end

      # Sync the hash interface with attribute values
      def sync_colors_hash
        @colors_hash = COLOR_SLOTS.to_h do |key, attr, *_|
          color = color_by_name(attr)
          [key, color&.value] if color
        end.compact
      end

      # Get a color by name
      #
      # @param color_name [String, Symbol] The color name (e.g., :accent1)
      # @return [String, nil] The RGB hex color value
      def [](color_name)
        attr_name = color_name.to_sym == :folHlink ? :fol_hlink : color_name.to_sym
        color_obj = color_by_name(attr_name)
        color_obj&.value
      end

      def color_by_name(name)
        reader = COLOR_READERS[name.to_sym]
        reader&.call(self)
      end

      # Set a color by name
      #
      # @param color_name [String, Symbol] The color name
      # @param value [String] The RGB hex color value
      def []=(color_name, value)
        color_name = color_name.to_sym
        # Map folHlink to fol_hlink for attribute access
        attr_name = color_name == :folHlink ? :fol_hlink : color_name

        # Create appropriate color class instance (unknown names fall
        # back to Dk1Color, as before)
        color_obj = COLOR_CLASSES.fetch(attr_name, Dk1Color).new
        color_obj.rgb = value
        assign_color_by_name(attr_name, color_obj)
        @colors_hash[color_name] = value
      end

      def assign_color_by_name(name, color_obj)
        writer = COLOR_WRITERS[name.to_sym]
        return unless writer

        writer.call(self, color_obj)
      end

      # Get all defined colors
      #
      # @return [Hash] All colors
      def all_colors
        sync_colors_hash
        @colors_hash
      end

      # Check if color scheme has a specific color defined
      #
      # @param color_name [String, Symbol] The color name
      # @return [Boolean] true if color is defined
      def has_color?(color_name)
        self[color_name] != nil
      end

      # Duplicate the color scheme
      #
      # Deep copy via XML round-trip — preserves system-color entries
      # (dk1/lt1 as windowText/window) and every color slot, not just
      # the standard hex values.
      #
      # @return [ColorScheme] A deep copy of this color scheme
      def dup
        self.class.from_xml(to_xml)
      end
    end
  end
end
