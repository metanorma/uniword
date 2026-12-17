# frozen_string_literal: true

module Uniword
  module Mhtml
    # HTML MIME part — the main document content in an MHTML file.
    #
    # Contains the Word HTML document with embedded XML metadata
    # (DocumentProperties, WordDocument settings, LatentStyles).
    class HtmlPart < MimePart
      # Parse the decoded HTML with Moxml (Leptris HTML parser)
      def html_document
        @html_document ||= Moxml.new.parse_html(decoded_content)
      end

      # Extract the <head> element as string
      def head_html
        node = html_document.at_xpath(".//head")
        node ? node.to_xml : ""
      end

      # Extract the <body> element inner HTML
      def body_html
        node = html_document.at_xpath(".//body")
        node ? node.children.map(&:to_xml).join : ""
      end

      # Extract inline CSS styles from <style> tags
      def css_styles
        html_document.xpath(".//style").map(&:content).join("\n")
      end

      # Extract DocumentProperties XML from HTML head comments.
      #
      # Returns the <o:DocumentProperties> element as a string
      # with namespace declarations for lutaml-model parsing.
      def document_properties_xml
        extract_office_xml("DocumentProperties",
                           "urn:schemas-microsoft-com:office:office", "o")
      end

      # Extract OfficeDocumentSettings XML from HTML head comments.
      def office_document_settings_xml
        extract_office_xml("OfficeDocumentSettings",
                           "urn:schemas-microsoft-com:office:office", "o")
      end

      # Extract WordDocument XML from HTML head comments.
      def word_document_xml
        extract_office_xml("WordDocument",
                           "urn:schemas-microsoft-com:office:word", "w")
      end

      # Extract LatentStyles XML from HTML head comments.
      def latent_styles_xml
        extract_office_xml("LatentStyles",
                           "urn:schemas-microsoft-com:office:word", "w")
      end

      # The document head element.
      def head_element
        html_document.at_xpath(".//head")
      end

      # Extract all <xml> blocks from head
      def xml_blocks
        head = head_element
        head&.xpath("comment()")&.filter_map do |comment|
          text = comment.text
          ::Regexp.last_match(1).strip if text =~ %r{<xml>(.*?)</xml>}m
        end || []
      end

      # Get the full HTML string
      def to_html
        html_document.to_s
      end

      # Get the body inner HTML
      def body_inner_html
        body_html
      end

      private

      # Extract a specific root element from MHTML head XML comments.
      #
      # MHTML embeds Office XML in <!--[if gte mso 9]> comments.
      # This method finds the requested root element and wraps it
      # with proper namespace declarations for lutaml-model.
      def extract_office_xml(element_name, namespace_uri, prefix)
        head = head_element
        return nil unless head

        tag = "#{prefix}:#{element_name}"
        head.xpath("comment()").each do |comment|
          xml = match_office_xml(comment.text, tag)
          return ensure_namespace(xml, tag, namespace_uri, prefix) if xml
        end
        nil
      end

      def match_office_xml(text, tag)
        return nil unless text.include?("<#{tag}")

        pattern = %r{(<#{tag}[^>]*>.*?</#{tag}>)}m
        match = text.match(pattern)
        match && match[1]
      end

      def ensure_namespace(xml, tag, namespace_uri, prefix)
        ns_decl = "xmlns:#{prefix}=\"#{namespace_uri}\""
        return xml if xml.include?(ns_decl)

        xml.sub(/(<#{tag})/, "\\1 #{ns_decl}")
      end
    end
  end
end
