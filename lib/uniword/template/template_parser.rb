# frozen_string_literal: true

# All Template classes autoloaded via lib/uniword/template.rb

module Uniword
  module Template
    # Parses template syntax from Word document comments.
    #
    # Extracts template markers (variables, loops, conditionals) from
    # comments attached to document elements. Converts Uniword template
    # syntax into structured marker objects.
    #
    # Responsibility: Marker extraction only
    # Single Responsibility Principle: Does NOT render or validate
    #
    # Template Syntax:
    # - {{variable}} - Variable substitution
    # - {{object.property}} - Nested property access
    # - {{@each collection}} - Loop start
    # - {{@end}} - Loop/conditional end
    # - {{@if condition}} - Conditional start
    # - {{@unless condition}} - Negative conditional
    #
    # @example Parse simple template
    #   parser = TemplateParser.new(document)
    #   markers = parser.parse
    #   # Returns array of TemplateMarker objects
    class TemplateParser
      MARKER_PATTERNS = [
        [/^\{\{@each\s+(\w+(\.\w+)*)\}\}$/, :loop_start],
        [/^\{\{@end\}\}$/, :loop_end],
        [/^\{\{@if\s+(.+)\}\}$/, :conditional_start],
        [/^\{\{@unless\s+(.+)\}\}$/, :negated_conditional_start],
        [/^\{\{([^@].+?)\}\}$/, :variable],
      ].freeze
      Ractor.make_shareable(MARKER_PATTERNS)

      MARKER_BUILDERS = {
        loop_start: lambda do |match, element, position|
          TemplateMarker.new(
            type: :loop_start,
            collection: match[1],
            element: element,
            position: position,
          )
        end,
        loop_end: lambda do |_match, element, position|
          TemplateMarker.new(
            type: :loop_end,
            element: element,
            position: position,
          )
        end,
        conditional_start: lambda do |match, element, position|
          TemplateMarker.new(
            type: :conditional_start,
            condition: match[1],
            element: element,
            position: position,
          )
        end,
        negated_conditional_start: lambda do |match, element, position|
          TemplateMarker.new(
            type: :conditional_start,
            condition: "!(#{match[1]})",
            element: element,
            position: position,
          )
        end,
        variable: lambda do |match, element, position|
          TemplateMarker.new(
            type: :variable,
            expression: match[1].strip,
            element: element,
            position: position,
          )
        end,
      }.freeze
      Ractor.make_shareable(MARKER_BUILDERS)

      # Initialize parser with document
      #
      # @param document [Document] Document to parse
      def initialize(document)
        @document = document
        @markers = []
      end

      # Parse all markers from document
      #
      # Iterates through paragraphs and tables, extracting markers
      # from comments. Returns markers sorted by document position.
      #
      # @return [Array<TemplateMarker>] Sorted array of markers
      def parse
        @markers = []

        # Parse paragraphs
        parse_paragraphs(@document.paragraphs)

        # Parse tables
        parse_tables(@document.tables) if @document.tables.any?

        # Sort markers by document order
        @markers.sort_by(&:position)
      end

      private

      # Parse markers from paragraphs
      #
      # @param paragraphs [Array<Paragraph>] Paragraphs to parse
      # @return [void]
      def parse_paragraphs(paragraphs)
        paragraphs.each_with_index do |para, index|
          collect_element_comments(para, index)

          next unless para.is_a?(Uniword::Wordprocessingml::Paragraph)

          para.runs.each { |run| collect_element_comments(run, index) }
        end
      end

      def collect_element_comments(element, index)
        return unless element.is_a?(Uniword::CommentsPart) && element.comments

        element.comments.each do |comment|
          marker = parse_comment_text(comment.text, element, index)
          @markers << marker if marker
        end
      end

      # Parse markers from tables
      #
      # @param tables [Array<Table>] Tables to parse
      # @return [void]
      def parse_tables(tables)
        tables.each_with_index do |table, table_index|
          next unless table.is_a?(Uniword::Wordprocessingml::Table)

          base_position = @document.paragraphs.size + (table_index * 100)
          table.rows.each_with_index do |row, row_index|
            parse_table_row(row, base_position + (row_index * 10))
          end
        end
      end

      def parse_table_row(row, row_position)
        collect_element_comments(row, row_position)
        return unless row.is_a?(Uniword::Wordprocessingml::TableRow)

        row.cells.each do |cell|
          next unless cell.is_a?(Uniword::Wordprocessingml::TableCell)

          parse_paragraphs(cell.paragraphs)
        end
      end

      # Parse comment text to extract marker
      #
      # @param text [String] Comment text
      # @param element [Element] Document element
      # @param position [Integer] Document position
      # @return [TemplateMarker, nil] Marker or nil if not valid syntax
      def parse_comment_text(text, element, position)
        return nil unless text

        clean_text = text.strip
        MARKER_PATTERNS.each do |pattern, kind|
          match = clean_text.match(pattern)
          return MARKER_BUILDERS[kind].call(match, element, position) if match
        end
        nil
      end
    end
  end
end
