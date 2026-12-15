# frozen_string_literal: true

module Uniword
  module Transformation
    # Builds metadata, document properties, and file parts for MHTML output.
    #
    # Extracted from OoxmlToMhtmlConverter for separation of responsibilities.
    #
    # @api private
    class MhtmlMetadataBuilder
      def initialize(document, core_properties, relationships, document_name)
        @document = document
        @core_properties = core_properties
        @relationships = relationships
        @provided_document_name = document_name
      end

      # Get the core properties to use (provided or from document)
      def core_properties
        @core_properties || @document.core_properties
      end

      # Get document name - use provided name, or extract from relationships,
      # or default
      def document_name
        @document_name ||= @provided_document_name || resolve_document_name
      end

      def resolve_document_name
        relationship_name || file_name_fallback
      rescue StandardError => e
        log_name_fallback(e)
        "document"
      end

      def relationship_name
        return nil unless @relationships

        rel = @relationships.relationships.find do |r|
          r.target.to_s.include?("document.xml")
        end
        return nil unless rel

        parts = rel.target.split("/")
        parts.last&.sub(/\.xml$/, "")
      end

      def file_name_fallback
        rels = @document.document_rels&.relationships
        location = rels&.first&.target || "document"
        File.basename(location, ".*")
      end

      def log_name_fallback(error)
        Uniword.logger&.debug do
          "Falling back to 'document' name: #{error.message}"
        end
      end

      # Build document properties from core properties
      def build_document_properties
        props = Uniword::Mhtml::Metadata::DocumentProperties.new
        core = core_properties
        apply_core_properties(props, core) if core.is_a?(Uniword::Ooxml::CoreProperties)
        props
      end

      def apply_core_properties(props, core)
        apply_creator_properties(props, core)
        apply_modified_properties(props, core)
        props.application = "Microsoft Word"
      end

      def apply_creator_properties(props, core)
        props.author = core.creator.to_s if core.creator
        props.created = core.created.value.to_s if core.created
      end

      def apply_modified_properties(props, core)
        props.last_author = core.last_modified_by.to_s if core.last_modified_by
        props.last_saved = core.modified.value.to_s if core.modified
      end

      # Build filelist.xml part
      def build_filelist_part
        part = Uniword::Mhtml::XmlPart.new
        part.content_type = 'text/xml; charset="utf-8"'
        part.content_transfer_encoding = "quoted-printable"
        part.raw_content = filelist_xml
        part.content_location = "file:///C:/D057922B/#{document_name}.fld/filelist.xml"
        part
      end

      def filelist_xml
        <<~XML
          <xml xmlns:o="urn:schemas-microsoft-com:office:office">
            <o:MainFile HRef="../#{document_name}.htm"/>
            <o:File HRef="filelist.xml"/>
            #{filelist_image_entries}
          </xml>
        XML
      end

      def filelist_image_entries
        parts = @document.image_parts
        return "" unless parts && !parts.empty?

        parts.map do |_r_id, part|
          %(<o:File HRef="#{part.target}"/>)
        end.join("\n            ")
      end

      # Build image parts from document.image_parts
      def build_image_parts
        parts = @document.image_parts
        return [] unless parts && !parts.empty?

        parts.map { |_r_id, image_part| build_image_part(image_part) }
      end

      def build_image_part(image_part)
        part = Uniword::Mhtml::ImagePart.new
        part.content_type = image_part.content_type || "image/png"
        part.content_transfer_encoding = "base64"
        part.raw_content = image_part.data
        part.content_location = "file:///C:/D057922B/#{document_name}.fld/#{image_part.target}"
        part
      end

      # Build the o:DocumentProperties content lines
      def build_metadata_comments
        props = core_properties
        return "" unless props

        doc_props = []
        append_author_lines(doc_props, props)
        doc_props << " <o:TotalTime>0</o:TotalTime>"
        append_date_lines(doc_props, props)
        append_stat_lines(doc_props, calculate_document_stats)
        doc_props.join("\n")
      end

      def append_author_lines(doc_props, props)
        return unless props.is_a?(Uniword::Ooxml::CoreProperties)

        doc_props << " <o:Author>#{escape_xml(props.creator)}</o:Author>" if props.creator
        doc_props << " <o:LastAuthor>#{escape_xml(props.last_modified_by)}</o:LastAuthor>" if props.last_modified_by
        doc_props << " <o:Revision>#{escape_xml(props.revision)}</o:Revision>" if props.revision
      end

      def append_date_lines(doc_props, props)
        return unless props.is_a?(Uniword::Ooxml::CoreProperties)

        doc_props << " <o:Created>#{escape_xml(props.created.value)}</o:Created>" if props.created
        doc_props << " <o:LastSaved>#{escape_xml(props.modified.value)}</o:LastSaved>" if props.modified
      end

      def append_stat_lines(doc_props, stats)
        doc_props << " <o:Pages>#{stats[:pages]}</o:Pages>"
        doc_props << " <o:Words>#{stats[:words]}</o:Words>"
        doc_props << " <o:Characters>#{stats[:characters]}</o:Characters>"
        doc_props << " <o:Lines>#{stats[:lines]}</o:Lines>"
        doc_props << " <o:Paragraphs>#{stats[:paragraphs]}</o:Paragraphs>"
        doc_props << " <o:CharactersWithSpaces>#{stats[:characters_with_spaces]}</o:CharactersWithSpaces>"
        doc_props << " <o:Version>16.00</o:Version>"
      end

      # Build o:CustomDocumentProperties for AssetID and other custom fields
      def build_custom_document_properties
        asset_id = custom_property("AssetID")
        return "" unless asset_id

        <<~XML
          <o:CustomDocumentProperties xmlns:o="urn:schemas-microsoft-com:office:office">
           <o:AssetID dt:dt="string">#{escape_xml(asset_id)}</o:AssetID>
          </o:CustomDocumentProperties>
        XML
      end

      # Build meta tags for the head
      def build_meta_tags
        <<~META
          <meta http-equiv=Content-Type content="text/html; charset=utf-8">
          <meta name=ProgId content=Word.Document>
          <meta name=Generator content="Microsoft Word 15">
          <meta name=Originator content="Microsoft Word 15">
        META
      end

      # Build link tags for the head
      def build_link_tags
        <<~LINK
          <link rel=File-List href="#{document_name}.fld/filelist.xml">
        LINK
      end

      private

      # Calculate document statistics from content
      def calculate_document_stats
        body = @document.body
        return empty_document_stats unless body

        paragraphs = paragraph_elements(body)
        words, characters, lines = paragraph_totals(paragraphs)
        pages = [1, (words / 500.0).ceil, (lines / 24.0).ceil].max
        { words: words, characters: characters, paragraphs: paragraphs.size,
          lines: lines, pages: pages,
          characters_with_spaces: characters + paragraphs.size }
      end

      def paragraph_elements(body)
        body.elements.grep(Uniword::Wordprocessingml::Paragraph)
      end

      def paragraph_totals(paragraph_elements)
        words = 0
        characters = 0
        lines = 0
        paragraph_elements.each do |element|
          element_words, element_chars = paragraph_run_totals(element)
          words += element_words
          characters += element_chars
          lines += [1, (element_chars / 80.0).ceil].max
        end
        [words, characters, lines]
      end

      def paragraph_run_totals(element)
        words = 0
        chars = 0
        element.runs.each do |run|
          text = run.text_string
          chars += text.length
          words += text.split.length
        end
        [words, chars]
      end

      def empty_document_stats
        { words: 0, characters: 0, paragraphs: 0, lines: 0, pages: 1,
          characters_with_spaces: 0 }
      end

      # Get a custom document property by name
      def custom_property(name)
        cp = @document.custom_properties
        return nil unless cp

        prop = cp.properties.find { |p| p.name == name }
        return nil unless prop

        prop.lpwstr || prop.lpstr || prop.bstr
      end

      # Escape XML special characters
      def escape_xml(text)
        text.to_s
          .gsub("&", "&amp;")
          .gsub("<", "&lt;")
          .gsub(">", "&gt;")
          .gsub('"', "&quot;")
          .gsub("'", "&apos;")
      end
    end
  end
end
