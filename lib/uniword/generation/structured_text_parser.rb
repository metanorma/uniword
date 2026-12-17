# frozen_string_literal: true

require "yaml"

module Uniword
  module Generation
    # Parses structured text files into content elements.
    #
    # Supports two input formats:
    # - YAML (.yml/.yaml): content array with element, text, style keys
    # - Markdown (.md): heading levels, notes, examples via conventions
    #
    # Returns an array of hashes, each with :element, :text, :style,
    # and optional :children keys.
    #
    # @example Parse YAML content
    #   elements = StructuredTextParser.parse("content.yml")
    #
    # @example Parse Markdown content
    #   elements = StructuredTextParser.parse("document.md")
    class StructuredTextParser
      HEADING_PATTERNS = {
        "heading_6" => /\A6\s+(.+)/,
        "heading_5" => /\A5\s+(.+)/,
        "heading_4" => /\A4\s+(.+)/,
        "heading_3" => /\A3\s+(.+)/,
        "heading_2" => /\A2\s+(.+)/,
        "heading_1" => /\A#\s+(.+)/,
      }.freeze

      # Parse a structured text file into content elements.
      #
      # @param input_path [String] Path to .yml, .yaml, or .md file
      # @return [Array<Hash>] Array of content element hashes
      # @raise [ArgumentError] if file format is unsupported
      def self.parse(input_path)
        validate_path(input_path)
        ext = File.extname(input_path).downcase
        content = File.read(input_path, encoding: "UTF-8")
        parse_content(ext, content)
      end

      class << self
        private

        def parse_content(ext, content)
          case ext
          when ".yml", ".yaml" then parse_yaml(content)
          when ".md" then parse_markdown(content)
          else
            raise ArgumentError,
                  "Unsupported format: #{ext}. Use .yml, .yaml, or .md"
          end
        end

        def validate_path(path)
          return if File.exist?(path)

          raise ArgumentError, "File not found: #{path}"
        end

        def parse_yaml(content)
          data = YAML.safe_load(content)

          unless data.is_a?(Hash) && data["content"].is_a?(Array)
            raise ArgumentError,
                  "YAML must have a 'content' array at top level"
          end

          data["content"].map { |item| normalize_element(item) }
        end

        def parse_markdown(content)
          elements = []
          lines = content.lines(chomp: true)

          lines.each do |line|
            stripped = line.strip
            next if stripped.empty?
            next if stripped.start_with?("---")

            elements << parse_markdown_line(stripped)
          end

          elements
        end

        def parse_markdown_line(line)
          heading_element(line) || quoted_element(line) || body_element(line)
        end

        def heading_element(line)
          HEADING_PATTERNS.each do |element, pattern|
            match = line.match(pattern)
            return build_element(element, match[1].strip) if match
          end
          nil
        end

        def quoted_element(line)
          match = line.match(/\A>\s*(?:NOTE|Note)[:\s]*(.*)/)
          return quoted_text("note", "NOTE", match[1]) if match

          match = line.match(/\A>\s*(?:EXAMPLE|Example)[:\s]*(.*)/)
          return quoted_text("example", "EXAMPLE", match[1]) if match

          match = line.match(/\A>\s*(.+)/)
          return build_element("note", match[1].strip) if match

          nil
        end

        def quoted_text(element, default_text, content)
          text = content.to_s.strip
          text = default_text if text.empty?
          build_element(element, text)
        end

        def body_element(line)
          return nil if line.match?(/\A---\s*$/) || line.match?(/\A[*_-]{3,}\s*$/)

          build_element("body", line)
        end

        def normalize_element(item)
          return build_element("body", "") unless item.is_a?(Hash)

          element = item["element"].to_s
          text = item["text"].to_s
          style = item["style"]

          result = { element: element, text: text }
          result[:style] = style if style
          result[:children] = item["children"] if item["children"]
          result
        end

        def build_element(element, text)
          { element: element, text: text }
        end
      end
    end
  end
end
