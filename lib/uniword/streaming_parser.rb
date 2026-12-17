# frozen_string_literal: true

module Uniword
  # Streaming parser for large DOCX documents.
  #
  # This parser uses SAX-based parsing to process large documents
  # without loading the entire DOM into memory. It's designed for
  # scenarios where memory efficiency is critical.
  #
  # @example Parse a large document
  #   parser = Uniword::StreamingParser.new
  #   document = parser.parse_file('large_document.docx')
  class StreamingParser
    # Threshold for when to use streaming (in bytes)
    # Documents larger than this will use streaming by default
    STREAMING_THRESHOLD = 10 * 1024 * 1024 # 10MB

    # Initialize the streaming parser
    def initialize
      @paragraph_limit = nil
      @table_limit = nil
    end

    # Set limits for how many elements to parse
    #
    # @param paragraphs [Integer, nil] Maximum paragraphs to parse
    # @param tables [Integer, nil] Maximum tables to parse
    # @return [void]
    def set_limits(paragraphs: nil, tables: nil)
      @paragraph_limit = paragraphs
      @table_limit = tables
    end

    # Determine if file should use streaming based on size
    #
    # @param file_path [String] Path to the file
    # @return [Boolean] true if file is large enough for streaming
    def self.should_stream?(file_path)
      File.size(file_path) > STREAMING_THRESHOLD
    rescue Errno::ENOENT, Errno::EACCES
      false
    end

    # Parse a large DOCX document with streaming
    #
    # @param zip_content [Hash] Extracted ZIP content from DOCX
    # @return [Document] The parsed document
    def parse_streaming(zip_content)
      document = Wordprocessingml::DocumentRoot.new
      document_xml = zip_content["word/document.xml"]

      return document unless document_xml

      # Stream via Moxml's SAX parser
      handler = DocumentSaxHandler.new(document, @paragraph_limit, @table_limit)
      Moxml.new.config.adapter.sax_parse(document_xml, handler)

      document
    end

    # SAX handler for streaming document parsing
    class DocumentSaxHandler < Moxml::SAX::Handler
      attr_reader :document

      PROPERTY_ELEMENTS = %w[pPr rPr tblPr trPr tcPr].freeze

      def initialize(document, paragraph_limit = nil, table_limit = nil)
        super()
        @document = document
        @paragraph_limit = paragraph_limit
        @table_limit = table_limit
        @paragraph_count = 0
        @table_count = 0
        reset_state
        @start_handlers = build_start_handlers
        @end_handlers = build_end_handlers
      end

      def reset_state
        @current_element = nil
        @current_paragraph = nil
        @current_run = nil
        @current_text = nil
        @current_table = nil
        @current_row = nil
        @current_cell = nil
        @in_properties = false
        @element_stack = []
      end

      def build_start_handlers
        {
          "p" => -> { start_paragraph },
          "r" => -> { start_run },
          "t" => -> { start_text },
          "tbl" => -> { start_table },
          "tr" => -> { start_table_row },
          "tc" => -> { start_table_cell },
        }
      end

      def build_end_handlers
        {
          "p" => -> { end_paragraph },
          "r" => -> { end_run },
          "t" => -> { end_text },
          "tbl" => -> { end_table },
          "tr" => -> { end_table_row },
          "tc" => -> { end_table_cell },
        }
      end

      # Called when an element starts
      def on_start_element(name, _attributes = {}, _namespaces = {})
        name = local_name(name)
        @element_stack.push(name)
        if PROPERTY_ELEMENTS.include?(name)
          @in_properties = true
        else
          @start_handlers[name]&.call
        end
      end

      # Called when an element ends
      def on_end_element(name)
        name = local_name(name)
        @element_stack.pop
        if PROPERTY_ELEMENTS.include?(name)
          @in_properties = false
        else
          @end_handlers[name]&.call
        end
      end

      # Called when text content is encountered
      def on_characters(string)
        return unless @current_text

        @current_text << string
      end

      private

      # Strip any namespace prefix from a SAX element name.
      def local_name(name)
        name.split(":").last
      end

      # Check if we've hit paragraph limit
      def paragraph_limit_reached?
        @paragraph_limit && @paragraph_count >= @paragraph_limit
      end

      # Check if we've hit table limit
      def table_limit_reached?
        @table_limit && @table_count >= @table_limit
      end

      # Start parsing a paragraph
      def start_paragraph
        return if paragraph_limit_reached?

        @current_paragraph = Wordprocessingml::Paragraph.new
        @paragraph_count += 1
      end

      # End parsing a paragraph
      def end_paragraph
        return unless @current_paragraph

        if @current_table
          # Paragraph inside table cell
          @current_cell&.paragraphs&.<< @current_paragraph
        else
          # Top-level paragraph
          @document.body.paragraphs << @current_paragraph
        end

        @current_paragraph = nil
      end

      # Start parsing a run
      def start_run
        return unless @current_paragraph

        @current_run = Wordprocessingml::Run.new
      end

      # End parsing a run
      def end_run
        return unless @current_run && @current_paragraph

        @current_paragraph.runs << @current_run
        @current_run = nil
      end

      # Start parsing text
      def start_text
        return unless @current_run

        @current_text = +""
      end

      # End parsing text
      def end_text
        return unless @current_text && @current_run

        @current_run.text = [Wordprocessingml::Text.new(content: @current_text)]
        @current_text = nil
      end

      # Start parsing a table
      def start_table
        return if table_limit_reached?

        @current_table = Wordprocessingml::Table.new
        @table_count += 1
      end

      # End parsing a table
      def end_table
        return unless @current_table

        @document.body.tables << @current_table
        @current_table = nil
      end

      # Start parsing a table row
      def start_table_row
        return unless @current_table

        @current_row = Wordprocessingml::TableRow.new
      end

      # End parsing a table row
      def end_table_row
        return unless @current_row && @current_table

        @current_table.rows << @current_row
        @current_row = nil
      end

      # Start parsing a table cell
      def start_table_cell
        return unless @current_row

        @current_cell = Wordprocessingml::TableCell.new
      end

      # End parsing a table cell
      def end_table_cell
        return unless @current_cell && @current_row

        @current_row.cells << @current_cell
        @current_cell = nil
      end
    end

    # Parse document metadata without loading full content
    #
    # This is useful for getting document stats quickly
    #
    # @param zip_content [Hash] Extracted ZIP content
    # @return [Hash] Document metadata
    def parse_metadata_only(zip_content)
      document_xml = zip_content["word/document.xml"]
      return {} unless document_xml

      {
        paragraph_count: document_xml.scan(/<w:p[ >]/).size,
        table_count: document_xml.scan(/<w:tbl[ >]/).size,
        has_images: document_xml.include?("<w:drawing"),
      }
    end
  end
end
