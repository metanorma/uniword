# frozen_string_literal: true

module Uniword
  module Resource
    # SERVICE for color transformations
    # Pure functions - no state, no side effects
    class ColorTransformer
      # Shift ranges (in HSL)
      HUE_SHIFT_RANGE = (-15..15)
      SATURATION_SHIFT_RANGE = (-10..10)
      LIGHTNESS_SHIFT_RANGE = (-10..10)

      # Transform a hex color by shifting HSL values
      #
      # @param hex_color [String] Hex color code (e.g., "#FF0000" or "FF0000")
      # @param hue_shift [Integer] Hue shift in degrees (-15..15)
      # @param saturation_shift [Integer] Saturation shift percent (-10..10)
      # @param lightness_shift [Integer] Lightness shift percent (-10..10)
      # @return [String] Transformed hex color
      def self.shift_color(hex_color, hue_shift:, saturation_shift:,
                           lightness_shift:)
        return hex_color if hsl_shifts_zero?(hue_shift, saturation_shift,
                                             lightness_shift)

        hsl = rgb_to_hsl(hex_to_rgb(hex_color))
        apply_hsl_shifts(hsl, hue_shift: hue_shift,
                              saturation_shift: saturation_shift,
                              lightness_shift: lightness_shift)
        rgb_to_hex(hsl_to_rgb(hsl))
      end

      def self.hsl_shifts_zero?(hue_shift, saturation_shift, lightness_shift)
        hue_shift.zero? && saturation_shift.zero? && lightness_shift.zero?
      end

      def self.apply_hsl_shifts(hsl, hue_shift:, saturation_shift:,
                                lightness_shift:)
        hsl[:h] = (hsl[:h] + hue_shift) % 360
        hsl[:s] = (hsl[:s] + saturation_shift).clamp(0, 100)
        hsl[:l] = (hsl[:l] + lightness_shift).clamp(0, 100)
        hsl
      end

      # Transform all colors in a color scheme
      #
      # @param color_scheme [Themes::ColorScheme] Color scheme to transform
      # @param hue_shift [Integer] Hue shift in degrees
      # @param saturation_shift [Integer] Saturation shift percent
      # @param lightness_shift [Integer] Lightness shift percent
      # @return [Themes::ColorScheme] Transformed color scheme
      def self.transform_color_scheme(color_scheme, hue_shift:,
                                      saturation_shift:, lightness_shift:)
        shifts = { hue_shift: hue_shift, saturation_shift: saturation_shift,
                   lightness_shift: lightness_shift }
        color_scheme.dup.tap do |scheme|
          scheme.colors&.each_value do |color|
            transform_scheme_color(color, shifts)
          end
        end
      end

      def self.transform_scheme_color(color, shifts)
        return unless color.is_a?(Uniword::Drawingml::SrgbColor)
        return unless color.val&.match?(/^[0-9A-Fa-f]{6}$/)

        color.val = shift_color(color.val, **shifts)
      end

      # Convert hex color to RGB hash
      #
      # @param hex [String] Hex color code
      # @return [Hash] RGB hash with :r, :g, :b keys
      def self.hex_to_rgb(hex)
        hex = hex.sub(/^#/, "")
        { r: hex[0..1].to_i(16), g: hex[2..3].to_i(16), b: hex[4..5].to_i(16) }
      end

      # Convert RGB hash to hex color
      #
      # @param rgb [Hash] RGB hash with :r, :g, :b keys
      # @return [String] Hex color code with # prefix
      def self.rgb_to_hex(rgb)
        format("#%<r>02X%<g>02X%<b>02X", r: rgb[:r], g: rgb[:g], b: rgb[:b])
      end

      # Convert RGB to HSL
      #
      # @param rgb [Hash] RGB hash with :r, :g, :b keys (0-255)
      # @return [Hash] HSL hash with :h (0-360), :s (0-100), :l (0-100)
      def self.rgb_to_hsl(rgb)
        red, green, blue = rgb_components(rgb)
        hue, saturation, lightness = hsl_components(red, green, blue)
        { h: hue.round, s: (saturation * 100).round, l: (lightness * 100).round }
      end

      def self.rgb_components(rgb)
        %i[r g b].map { |key| rgb[key] / 255.0 }
      end

      def self.hsl_components(red, green, blue)
        max = [red, green, blue].max
        min = [red, green, blue].min
        lightness = (max + min) / 2.0
        return [0, 0, lightness] if max == min

        delta = max - min
        saturation = lightness > 0.5 ? delta / (2 - max - min) : delta / (max + min)
        [hue_channel(red, green, blue, max, delta), saturation, lightness]
      end

      def self.hue_channel(red, green, blue, max, delta)
        case max
        when red then (((green - blue) / delta) + (green < blue ? 6 : 0)) * 60
        when green then (((blue - red) / delta) + 2) * 60
        when blue then (((red - green) / delta) + 4) * 60
        end
      end

      # Convert HSL to RGB
      #
      # @param hsl [Hash] HSL hash with :h (0-360), :s (0-100), :l (0-100)
      # @return [Hash] RGB hash with :r, :g, :b keys (0-255)
      def self.hsl_to_rgb(hsl)
        hue = hsl[:h]
        saturation = hsl[:s] / 100.0
        lightness = hsl[:l] / 100.0
        red, green, blue = rgb_channels(hue, saturation, lightness)
        { r: (red * 255).round, g: (green * 255).round, b: (blue * 255).round }
      end

      def self.rgb_channels(hue, saturation, lightness)
        return [lightness, lightness, lightness] if saturation.zero?

        p_val, q_val = hsl_pq(lightness, saturation)
        [hue_to_rgb(p_val, q_val, (hue / 360.0) + (1 / 3.0)),
         hue_to_rgb(p_val, q_val, hue / 360.0),
         hue_to_rgb(p_val, q_val, (hue / 360.0) - (1 / 3.0))]
      end

      def self.hsl_pq(lightness, saturation)
        q_val = hsl_q(lightness, saturation)
        [(2 * lightness) - q_val, q_val]
      end

      def self.hsl_q(lightness, saturation)
        if lightness < 0.5
          lightness * (1 + saturation)
        else
          lightness + saturation - (lightness * saturation)
        end
      end

      def self.hue_to_rgb(p_val, q_val, offset)
        offset = normalized_offset(offset)
        delta = q_val - p_val
        return p_val + (delta * 6 * offset) if offset < 1 / 6.0
        return q_val if offset < 1 / 2.0
        return p_val + (delta * ((2 / 3.0) - offset) * 6) if offset < 2 / 3.0

        p_val
      end

      def self.normalized_offset(offset)
        offset += 1 if offset.negative?
        offset -= 1 if offset > 1
        offset
      end
    end
  end
end
