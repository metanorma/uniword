# frozen_string_literal: true

module Uniword
  module Mhtml
    # Image MIME part — embedded image (PNG, JPEG, GIF, etc.)
    class ImagePart < MimePart
      FORMAT_PATTERNS = [
        [/png/i, :png], [/jpeg|jpg/i, :jpeg], [/gif/i, :gif],
        [/bmp/i, :bmp], [/tiff/i, :tiff], [/svg/i, :svg],
        [/webp/i, :webp]
      ].freeze
      Ractor.make_shareable(FORMAT_PATTERNS)

      def image_data
        decoded_content
      end

      def image_data=(value)
        self.raw_content = value
      end

      def image_format
        FORMAT_PATTERNS.each do |pattern, format|
          return format if content_type.to_s.match?(pattern)
        end
        :unknown
      end
    end
  end
end
