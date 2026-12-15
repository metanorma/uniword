# frozen_string_literal: true

require "securerandom"
require "base64"

module Uniword
  module Infrastructure
    # Serializes Mhtml::Document to MHTML MIME format.
    #
    # Rebuilds the MIME multipart structure from the document model,
    # encoding content appropriately (QP for text, base64 for binary).
    #
    # @example Serialize to file
    #   packager = MimePackager.from_document(document)
    #   packager.package("output.doc")
    class MimePackager
      # RFC 2045: lines are at most 76 chars; the soft break '=' is the
      # 76th char, so it is emitted once 75 chars are on the line.
      QP_SOFT_BREAK_AT = 75

      attr_reader :document, :boundary

      # Create packager from an Mhtml::Document.
      #
      # @param document [Mhtml::Document] The document to serialize
      def initialize(document)
        @document = document
        @boundary = document.boundary || generate_boundary
      end

      # Create packager from document (class method for compatibility).
      def self.from_document(document)
        new(document)
      end

      # Package document to MHTML file.
      #
      # @param output_path [String] The output file path
      def package(output_path)
        raise ArgumentError, "Output path cannot be nil" if output_path.nil?
        raise ArgumentError, "Output path cannot be empty" if output_path.empty?

        File.binwrite(output_path, build_mime_content.encode("UTF-8"))
      end

      # Build complete MIME content as string.
      #
      # @return [String] The complete MHTML content
      def build_mime_content
        parts = mime_header_lines
        parts << build_part(document.html_part) if document.html_part
        parts.concat(other_part_lines)
        parts.concat(closing_lines)
        parts.join("\r\n")
      end

      private

      def mime_header_lines
        ["MIME-Version: 1.0",
         "Content-Type: multipart/related; boundary=\"#{boundary}\"",
         ""]
      end

      def other_part_lines
        document.parts.each_with_object([]) do |part, lines|
          lines << build_part(part) unless part == document.html_part
        end
      end

      def closing_lines
        ["--#{boundary}--", ""]
      end

      # Build a single MIME part.
      def build_part(part)
        lines = ["--#{boundary}"]
        lines.concat(part_header_lines(part))
        lines << ""
        lines << encoded_part_body(part)
        lines.join("\r\n")
      end

      def part_header_lines(part)
        lines = []
        add_header(lines, "Content-Location", part.content_location)
        add_header(lines, "Content-Transfer-Encoding",
                   part.content_transfer_encoding)
        if part.content_type
          add_header(lines, "Content-Type",
                     content_type_with_charset(part.content_type))
        end
        add_header(lines, "Content-ID", content_id_value(part.content_id))
        lines
      end

      def add_header(lines, name, value)
        return unless value

        lines << "#{name}: #{value}"
      end

      def content_type_with_charset(content_type)
        unless content_type.start_with?("text/") && !content_type.include?("charset")
          return content_type
        end

        "#{content_type}; charset=\"utf-8\""
      end

      def content_id_value(content_id)
        content_id && "<#{content_id}>"
      end

      def encoded_part_body(part)
        case part.content_transfer_encoding
        when "quoted-printable"
          quoted_printable_encode(part.raw_content)
        when "base64"
          base64_body(part.raw_content)
        else
          part.raw_content
        end
      end

      def base64_body(content)
        Base64.strict_encode64(content).gsub(/.{1,76}/, "\\0\r\n").rstrip
      end

      # Generate unique MIME boundary.
      def generate_boundary
        salt = SecureRandom.uuid.tr("-", ".")[0..17]
        "----=_NextPart_#{salt}"
      end

      # Quoted-printable encode content
      # Encodes special characters and uses soft line breaks
      # RFC 2045: only '=' (61) and control chars (0-31, 127) must be encoded
      def quoted_printable_encode(content)
        result = []
        line_length = 0
        content.bytes.each do |byte|
          line_length = append_qp_byte(result, byte, line_length)
        end
        result.join
      end

      def append_qp_byte(result, byte, line_length)
        token, added = quoted_printable_token(byte)
        result << token
        line_length += added
        return line_length if line_length < QP_SOFT_BREAK_AT

        result << "=\r\n"
        0
      end

      def quoted_printable_token(byte)
        return ["=%02X" % byte, 3] if qp_escape?(byte)

        [byte.chr, 1]
      end

      def qp_escape?(byte)
        byte == 61 || byte < 33 || byte > 126
      end
    end
  end
end
