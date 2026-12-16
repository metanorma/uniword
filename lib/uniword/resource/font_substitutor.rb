# frozen_string_literal: true

module Uniword
  module Resource
    # SERVICE for font substitution
    # Pure functions - no state, no side effects
    class FontSubstitutor
      # Font substitution map (MS fonts -> open-source alternatives)
      SUBSTITUTIONS = {
        "Calibri" => "Carlito",
        "Calibri Light" => "Carlito",
        "Cambria" => "Caladea",
        "Cambria Math" => "Caladea",
        "Arial" => "Liberation Sans",
        "Arial Black" => "Liberation Sans",
        "Times New Roman" => "Liberation Serif",
        "Courier New" => "Liberation Mono",
        "Segoe UI" => "Source Sans Pro",
        "Tahoma" => "Liberation Sans",
      }.freeze

      # Get substitute font name
      #
      # @param font_name [String] Original font name
      # @return [String] Substituted font name or original if no substitution
      def self.substitute(font_name)
        SUBSTITUTIONS[font_name] || registry_substitution(font_name) || font_name
      end

      # Get substitute for a specific script code
      #
      # @param script_code [String] OOXML script code (e.g., "Jpan", "Hans")
      # @param original_typeface [String] Original font name
      # @return [String] OFL typeface name
      def self.substitute_script(script_code, original_typeface)
        registry.dig("per_script", script_code) || substitute(original_typeface)
      end

      # Transform OOXML font scheme with full substitution
      # Handles Latin, EA, CS, and per-script entries
      #
      # @param font_scheme [Drawingml::FontScheme] Font scheme to transform
      # @return [Drawingml::FontScheme] Transformed font scheme
      def self.transform_font_scheme(font_scheme)
        font_scheme.dup.tap do |scheme|
          transform_latin_typeface(scheme.major_font_obj)
          transform_latin_typeface(scheme.minor_font_obj)
        end
      end

      # Transform friendly FontScheme with full substitution
      # Populates empty EA/CS fields from registry
      #
      # @param friendly [Themes::FontScheme] Friendly font scheme
      # @return [Themes::FontScheme] Transformed font scheme
      def self.transform_friendly_font_scheme(friendly)
        friendly.tap do |fs|
          transform_basic_fonts(fs)
          transform_script_fonts(fs)
        end
      end

      # Check font availability via Fontist
      #
      # @param font_name [String] Font name to check
      # @return [Boolean] true if font is available or Fontist is not installed
      def self.check_availability(font_name)
        return true unless defined?(Fontist)

        Fontist.available?(font_name)
      rescue StandardError => e
        Uniword.logger&.debug do
          "Font availability check failed for #{font_name}: #{e.message}"
        end
        false
      end

      # Load the OFL font registry
      #
      # @return [Hash] The font registry data
      def self.registry
        return @registry if @registry

        load_registry_data
      end

      # Reset cached registry (useful for testing)
      def self.reset_registry!
        @registry = nil
      end

      class << self
        private

        def transform_basic_fonts(scheme)
          scheme.major_font = substituted_font(scheme.major_font)
          scheme.minor_font = substituted_font(scheme.minor_font)
        end

        def transform_script_fonts(scheme)
          scheme.major_east_asian = east_asian_font(scheme.major_east_asian, :heading)
          scheme.minor_east_asian = east_asian_font(scheme.minor_east_asian, :body)
          scheme.major_complex_script =
            complex_script_font(scheme.major_complex_script, :heading)
          scheme.minor_complex_script =
            complex_script_font(scheme.minor_complex_script, :body)
        end

        def transform_latin_typeface(font_obj)
          return unless font_obj&.latin

          font_obj.latin.typeface = substitute(font_obj.latin.typeface)
        end

        def substituted_font(font_name)
          return font_name if font_name.nil? || font_name.empty?

          substitute(font_name)
        end

        def script_font_value(current, fallback)
          return fallback if current.to_s.empty?

          substitute(current)
        end

        def east_asian_font(current, role)
          script_font_value(current, registry.dig("east_asian", "japanese", role.to_s))
        end

        def complex_script_font(current, role)
          script_font_value(current, registry.dig("complex_script", "arabic", role.to_s))
        end

        def load_registry_data
          path = File.join(__dir__, "../../../data/resources/font_registry.yml")
          return {} unless File.exist?(path)

          require "yaml"
          @registry = YAML.load_file(path)
        end

        # Check registry substitutions as fallback
        def registry_substitution(font_name)
          subs = registry["substitutions"]
          subs&.dig(font_name)
        end
      end
    end
  end
end
