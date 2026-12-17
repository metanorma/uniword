# frozen_string_literal: true

module Uniword
  module Transformation
    # SERVICE for converting OOXML elements to HTML.
    #
    # Pure functions - no state, no side effects.
    # Used by Transformer when target_format is :mhtml.
    #
    # @example Convert OOXML document to HTML
    #   html = OoxmlToHtmlConverter.document_to_html(doc)
    #   # => "<html>..."
    #
    class OoxmlToHtmlConverter
      # Convert OOXML Document to HTML string
      #
      # @param document [Uniword::Wordprocessingml::DocumentRoot] OOXML document
      # @return [String] HTML content
      def self.document_to_html(document)
        body = document.body
        return "" unless body

        elements_html = body.elements.map { |e| element_to_html(e) }.join("\n")
        wrap_html(elements_html, document)
      end

      # Convert a single OOXML element to HTML
      #
      # @param element [Object] OOXML element
      # @return [String] HTML string
      def self.element_to_html(element)
        case element
        when Uniword::Wordprocessingml::Paragraph
          paragraph_to_html(element)
        when Uniword::Wordprocessingml::Table
          table_to_html(element)
        else
          ""
        end
      end

      # Convert OOXML Paragraph to HTML
      #
      # @param paragraph [Uniword::Wordprocessingml::Paragraph]
      # @return [String] HTML <p> element
      def self.paragraph_to_html(paragraph)
        runs_html = paragraph.runs.map { |r| run_to_html(r) }.join
        style = paragraph_style(paragraph)
        "<p#{style}>#{runs_html}</p>"
      end

      # Convert OOXML Run to HTML
      #
      # @param run [Uniword::Wordprocessingml::Run]
      # @return [String] HTML text content with inline formatting
      def self.run_to_html(run)
        text = escape_html(run.text_string)
        return text if text.empty?

        props = run.properties
        return text unless props

        apply_run_formatting(text, props)
      end

      def self.apply_run_formatting(text, props)
        text = bold_html(text, props)
        text = italic_html(text, props)
        text = underline_html(text, props)
        text = color_html(text, props)
        text = size_html(text, props)
        font_html(text, props)
      end

      def self.bold_html(text, props)
        props.bold&.on? ? "<strong>#{text}</strong>" : text
      end

      def self.italic_html(text, props)
        props.italic&.on? ? "<em>#{text}</em>" : text
      end

      def self.underline_html(text, props)
        props.underline&.value ? "<u>#{text}</u>" : text
      end

      def self.color_html(text, props)
        color = props.color&.value
        color ? "<span style=\"color:#{color}\">#{text}</span>" : text
      end

      def self.size_html(text, props)
        size = props.size&.value
        return text unless size

        "<span style=\"font-size:#{font_size_to_html(size)}\">#{text}</span>"
      end

      def self.font_html(text, props)
        ascii = props.font&.ascii
        return text unless ascii

        "<span style=\"font-family:'#{ascii}'\">#{text}</span>"
      end
      private_class_method :apply_run_formatting, :bold_html, :italic_html,
                           :underline_html, :color_html, :size_html, :font_html

      # Convert OOXML Table to HTML
      #
      # @param table [Uniword::Wordprocessingml::Table]
      # @return [String] HTML <table> element
      def self.table_to_html(table)
        rows_html = table.rows.map { |row| table_row_to_html(row) }.join("\n")
        "<table>\n#{rows_html}\n</table>"
      end

      # Convert OOXML TableRow to HTML
      #
      # @param row [Uniword::Wordprocessingml::TableRow]
      # @return [String] HTML <tr> element
      def self.table_row_to_html(row)
        cells_html = row.cells.map do |cell|
          table_cell_to_html(cell)
        end.join("\n")
        "<tr>\n#{cells_html}\n</tr>"
      end

      # Convert OOXML TableCell to HTML
      #
      # Nested tables (<w:tbl> inside <w:tc>) are rendered after the
      # cell's paragraphs; dropping them silently loses the whole nested
      # table from the HTML output while the DOCX keeps it.
      #
      # @param cell [Uniword::Wordprocessingml::TableCell]
      # @return [String] HTML <td> element
      def self.table_cell_to_html(cell)
        paragraphs_html = cell.paragraphs.map do |p|
          paragraph_to_html(p)
        end.join("\n")
        tables_html = Array(cell.tables).map do |tbl|
          table_to_html(tbl)
        end.join("\n")
        content = [paragraphs_html, tables_html].reject(&:empty?).join("\n")
        "<td>\n#{content}\n</td>"
      end

      # Wrap HTML content in full HTML document
      #
      # @param body_html [String] Body content HTML
      # @param document [Uniword::Wordprocessingml::DocumentRoot]
      # @return [String] Full HTML document
      def self.wrap_html(body_html, document)
        title = document.title ? escape_html(document.title) : "Document"
        core_props = document.core_properties
        author = core_props.is_a?(Uniword::Ooxml::CoreProperties) ? core_props.creator : nil

        meta_tags = []
        meta_tags << "<meta name=\"author\" content=\"#{escape_html(author)}\">" if author

        <<~HTML
          <!DOCTYPE html>
          <html>
          <head>
            <meta charset="utf-8">
            <title>#{title}</title>
            #{meta_tags.join("\n")}
          </head>
          <body>
          #{body_html}
          </body>
          </html>
        HTML
      end

      # Extract paragraph style attribute
      #
      # @param paragraph [Uniword::Wordprocessingml::Paragraph]
      # @return [String] HTML class/style attribute or empty string
      def self.paragraph_style(paragraph)
        style = paragraph.style
        return "" unless style

        " class=\"#{escape_html(style.to_s)}\""
      end

      # Convert OOXML font size (half-points) to HTML font size
      #
      # @param size_value [String, nil] Font size in half-points
      # @return [String] HTML font size with unit
      def self.font_size_to_html(size_value)
        return nil unless size_value

        # Convert half-points to points
        size_pts = size_value.to_f / 2
        "#{size_pts}pt"
      end

      # Escape HTML special characters
      #
      # @param text [String] Raw text
      # @return [String] Escaped text
      def self.escape_html(text)
        text.to_s
          .gsub("&", "&amp;")
          .gsub("<", "&lt;")
          .gsub(">", "&gt;")
          .gsub('"', "&quot;")
          .gsub("'", "&#39;")
      end
    end
  end
end
