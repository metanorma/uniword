# frozen_string_literal: true

require "base64"

module Uniword
  module Infrastructure
    # Parses MHTML (MIME HTML) files into Mhtml::Document model.
    #
    # Parses MIME multipart structure, decodes content transfer encodings,
    # creates typed MimePart objects, and populates Mhtml::Document.
    #
    # @example Parse an MHTML file
    #   parser = Uniword::Infrastructure::MimeParser.new
    #   document = parser.parse("document.mhtml")
    class MimeParser
      HEADER_FOOTER_TOKENS = %w[header footer plchdr].freeze

      PART_CLASSES = [
        [%r{text/html}i, Mhtml::HtmlPart],
        [%r{image/}i, Mhtml::ImagePart],
        [%r{application/vnd.ms-officetheme}i, Mhtml::ThemePart],
        [%r{text/xml|application/xml}i, Mhtml::XmlPart],
      ].freeze
      Ractor.make_shareable(PART_CLASSES)

      # Parse MHTML file and return a populated Mhtml::Document.
      #
      # @param path [String] The file path to parse
      # @return [Mhtml::Document] The parsed document
      # @raise [ArgumentError] if path is nil or file not found
      def parse(path)
        raise ArgumentError, "Path cannot be nil" if path.nil?
        raise ArgumentError, "File not found: #{path}" unless File.exist?(path)

        content = File.binread(path).force_encoding("UTF-8")
        parse_content(content)
      end

      # Parse MHTML content string.
      #
      # @param content [String] The MHTML content to parse
      # @return [Mhtml::Document] The parsed document
      def parse_content(content)
        @content = content
        @boundary = extract_boundary
        @raw_parts = split_parts

        document = Mhtml::Document.new
        document.boundary = @boundary
        @raw_parts.each { |part| add_parsed_part(document, part) }
        extract_metadata(document)
        document
      end

      private

      def add_parsed_part(document, part)
        mime_part = parse_mime_part(part)
        return unless mime_part

        if mime_part.is_a?(Mhtml::HtmlPart) && !document.html_part
          document.html_part = mime_part
        end
        document.add_part(mime_part)
      end

      # Extract MIME boundary from content.
      def extract_boundary
        match = @content.match(/boundary="([^"]+)"/) ||
          @content.match(/boundary=([^\s;]+)/)
        return match[1] if match

        raise "No MIME boundary found in content"
      end

      # Split content into raw MIME part strings.
      def split_parts
        parts = @content.split(/--#{Regexp.escape(@boundary)}/)
        parts.reject! { |p| p.strip.empty? || p.strip == "--" }
        # Skip the global MIME header (Content-Type: multipart/related)
        # Strip leading CRLF first since boundary lines end with \r\n
        parts.reject! do |p|
          p.gsub(/^\r?\n/, "").match?(/^Content-Type:\s*multipart/i)
        end
        parts
      end

      # Parse a single raw MIME part into a typed MimePart.
      def parse_mime_part(raw_part)
        headers, body = raw_part.split(/\r?\n\r?\n/, 2)
        return nil unless body

        # Strip leading CRLF from headers (boundary lines end with \r\n)
        headers = headers.gsub(/^\r?\n/, "")
        content_type = extract_header(headers, "Content-Type")
        mime_part = create_typed_part(content_type)
        return nil unless mime_part

        populate_mime_part(mime_part, headers, body, content_type)
        mime_part
      end

      def populate_mime_part(mime_part, headers, body, content_type)
        encoding = extract_header(headers, "Content-Transfer-Encoding")
        mime_part.content_type = content_type
        mime_part.content_location = extract_header(headers, "Content-Location")
        mime_part.content_transfer_encoding = encoding
        mime_part.content_id = extract_header(headers, "Content-ID")&.gsub(/[<>]/, "")
        mime_part.decoded_content = decode_body(body.rstrip, encoding)
      end

      # Decode a wire body into its content, per the declared
      # Content-Transfer-Encoding. Stored content is always decoded.
      # Tolerant of real-world corruption (Word truncates some base64
      # tails), so base64 uses the non-strict decoder.
      def decode_body(body, encoding)
        case encoding&.downcase
        when "base64"
          Base64.decode64(body)
        when "quoted-printable"
          decode_quoted_printable(body)
        else
          body&.force_encoding("UTF-8") || body
        end
      end

      # Decode in BINARY so hex escapes map 1:1 to bytes; single-pass
      # gsub, so an already-decoded byte is never re-decoded.
      def decode_quoted_printable(body)
        body.force_encoding("BINARY")
          .gsub(/=\r?\n/, "")
          .gsub(/=([0-9A-Fa-f]{2})/) do
            [::Regexp.last_match(1).hex].pack("C")
          end
          .force_encoding("UTF-8")
      end

      # Create a typed MimePart based on content type.
      def create_typed_part(content_type)
        return nil unless content_type

        _pattern, klass = PART_CLASSES.find { |re, _| content_type.match?(re) }
        klass ? klass.new : Mhtml::MimePart.new
      end

      # Extract header value from headers string.
      def extract_header(headers, header_name)
        if (match = headers.match(/^#{header_name}:\s*(.+?)$/i))
          match[1].strip
        end
      end

      # Extract metadata from HTML part into document model.
      def extract_metadata(document)
        html = document.html_part
        return unless html

        assign_metadata(document, html)
        document.latent_styles_raw = html.latent_styles_xml
        classify_header_footer_parts(document)
      end

      def assign_metadata(document, html)
        document.document_properties =
          xml_metadata(html.document_properties_xml,
                       Mhtml::Metadata::DocumentProperties)
        document.office_document_settings =
          xml_metadata(html.office_document_settings_xml,
                       Mhtml::Metadata::OfficeDocumentSettings)
        document.word_document_settings =
          xml_metadata(html.word_document_xml,
                       Mhtml::Metadata::WordDocumentSettings)
      end

      def xml_metadata(xml, klass)
        return unless xml

        klass.from_xml(xml)
      rescue StandardError => e
        label = klass.name.split("::").last
        Uniword.logger&.debug { "#{label} parse failed: #{e.message}" }
        klass.new
      end

      def classify_header_footer_parts(document)
        document.parts.each do |part|
          next unless header_footer_part?(part, document.html_part)

          idx = document.parts.index(part)
          document.parts[idx] = build_header_footer_part(part)
        end
      end

      def header_footer_part?(part, html_part)
        return false unless part.is_a?(Mhtml::HtmlPart)
        return false if part == html_part

        filename = part.filename
        HEADER_FOOTER_TOKENS.any? { |token| filename&.include?(token) }
      end

      def build_header_footer_part(part)
        hf = Mhtml::HeaderFooterPart.new
        hf.content_type = part.content_type
        hf.content_location = part.content_location
        hf.content_transfer_encoding = part.content_transfer_encoding
        hf.content_id = part.content_id
        hf.raw_content = part.raw_content
        hf
      end
    end
  end
end
