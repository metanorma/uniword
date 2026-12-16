# frozen_string_literal: true

module Uniword
  module Wordprocessingml
    # Factory class for creating paragraph Style instances
    #
    # Provides factory methods for common paragraph styles like
    # Normal, Heading1-9, etc.
    class ParagraphStyle
      # Heading level → font size (half-points)
      HEADING_SIZES = {
        1 => "32", 2 => "26", 3 => "24", 4 => "22", 5 => "20",
        6 => "20", 7 => "20", 8 => "20", 9 => "20"
      }.freeze

      # Heading level → font family
      HEADING_FONTS = {
        1 => "Calibri Light", 2 => "Calibri Light", 3 => "Calibri",
        4 => "Calibri", 5 => "Calibri", 6 => "Calibri",
        7 => "Calibri", 8 => "Calibri", 9 => "Calibri"
      }.freeze

      # Heading level → font color (hex)
      HEADING_COLORS = {
        1 => "2E74B5", 2 => "2E74B5", 3 => "1F4E79",
        4 => "2E74B5", 5 => "2E74B5", 6 => "1F3763",
        7 => "2E74B5", 8 => "2E74B5", 9 => "2E74B5"
      }.freeze

      # Create a Normal paragraph style
      #
      # @return [Style] Normal style instance
      def self.normal
        Style.new(
          type: "paragraph",
          styleId: "Normal",
          default: true,
          name: StyleName.new(val: "Normal"),
          qFormat: Properties::QuickFormat.new,
        )
      end

      # Create a Heading style for the given level
      #
      # @param level [Integer] Heading level (1-9)
      # @return [Style] Heading style instance
      def self.heading(level)
        validate_heading_level!(level)
        paragraph_style(
          style_id: "Heading#{level}",
          name: "Heading #{level}",
          priority: level + 8,
          extra: {
            pPr: create_heading_paragraph_properties(level),
            rPr: create_heading_run_properties(level),
          },
        )
      end

      # Create a Title style
      #
      # @return [Style] Title style instance
      def self.title
        paragraph_style(
          style_id: "Title", name: "Title", priority: 10,
          extra: { rPr: title_run_properties }
        )
      end

      # Create a Subtitle style
      #
      # @return [Style] Subtitle style instance
      def self.subtitle
        paragraph_style(
          style_id: "Subtitle", name: "Subtitle", priority: 11,
          extra: { rPr: subtitle_run_properties }
        )
      end

      # Create a Quote style
      #
      # @return [Style] Quote style instance
      def self.quote
        paragraph_style(
          style_id: "Quote", name: "Quote", priority: 29,
          extra: {
            pPr: ParagraphProperties.new(
              indentation: Properties::Indentation.new(left: "720"),
            ),
            rPr: RunProperties.new(italic: Properties::Italic.new),
          }
        )
      end

      # Create an Intense Quote style
      #
      # @return [Style] Intense Quote style instance
      def self.intense_quote
        paragraph_style(
          style_id: "IntenseQuote", name: "Intense Quote", priority: 30,
          based_on: "Quote",
          extra: { rPr: RunProperties.new(bold: Properties::Bold.new) }
        )
      end

      # Create paragraph properties for heading styles
      #
      # @param level [Integer] Heading level
      # @return [ParagraphProperties] Paragraph properties
      def self.create_heading_paragraph_properties(level)
        outline_level = [level - 1, 0].max

        ParagraphProperties.new(
          outline_level: Properties::OutlineLevel.new(value: outline_level.to_s),
          spacing: Properties::Spacing.new(before: (240 + (level * 80)).to_s,
                                           after: "0"),
        )
      end

      # Create run properties for heading styles
      #
      # @param level [Integer] Heading level
      # @return [RunProperties] Run properties
      def self.create_heading_run_properties(level)
        RunProperties.new(
          size: Properties::FontSize.new(value: HEADING_SIZES[level]),
          fonts: Properties::RunFonts.new(ascii: HEADING_FONTS[level],
                                          h_ansi: HEADING_FONTS[level]),
          color: Properties::ColorValue.new(value: HEADING_COLORS[level]),
          bold: Properties::Bold.new,
        )
      end

      class << self
        private

        def paragraph_style(style_id:, name:, priority:, based_on: "Normal",
                            extra: {})
          attrs = {
            type: "paragraph",
            styleId: style_id,
            name: StyleName.new(val: name),
            basedOn: BasedOn.new(val: based_on),
            nextStyle: Next.new(val: "Normal"),
            uiPriority: UiPriority.new(val: priority.to_s),
            qFormat: Properties::QuickFormat.new,
          }
          Style.new(**attrs, **extra)
        end

        def validate_heading_level!(level)
          return if (1..9).cover?(level)

          raise ArgumentError, "Heading level must be 1-9"
        end

        def title_run_properties
          RunProperties.new(
            size: Properties::FontSize.new(value: "56"),
            fonts: calibri_light_fonts,
          )
        end

        def subtitle_run_properties
          RunProperties.new(
            color: Properties::ColorValue.new(value: "595959"),
            size: Properties::FontSize.new(value: "28"),
            fonts: calibri_light_fonts,
          )
        end

        def calibri_light_fonts
          Properties::RunFonts.new(ascii: "Calibri Light", h_ansi: "Calibri Light")
        end
      end
    end
  end
end
