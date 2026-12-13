# frozen_string_literal: true

module Uniword
  module Docx
    # Content type injection and XML serialization for DOCX package parts.
    #
    # Handles the pre-serialization phase (injecting relationships and content
    # types) and the serialization phase (converting model objects to XML).
    #
    # Extracted from Package for separation of responsibilities.
    # Included in Package for backward compatibility.
    #
    # @api private
    module PackageSerialization
      DOCX_XML_OPTIONS = {
        encoding: "UTF-8",
        indent: 0,
        line_ending: "\r\n",
      }.freeze

      DOCX_PART_OPTIONS = {
        **DOCX_XML_OPTIONS,
        prefix: true,
        standalone: true,
      }.freeze

      DOCX_INFRA_OPTIONS = {
        **DOCX_XML_OPTIONS,
        declaration: true,
        standalone: true,
      }.freeze

      DOCX_PROPS_OPTIONS = {
        **DOCX_XML_OPTIONS,
        prefix: false,
        standalone: true,
      }.freeze

      # Inject content types and relationships for all package parts
      def inject_part_relationships(content, content_types, package_rels,
                                    document_rels)
        inject_media_parts(content, content_types, document_rels)
        inject_data_parts(content_types, package_rels, document_rels)
        inject_support_parts(content_types, document_rels)
      end

      # Serialize all package parts to XML and add to content hash
      def serialize_package_parts(content, content_types, package_rels,
                                  document_rels)
        serialize_package_core_parts(content, content_types, package_rels,
                                     document_rels)
        serialize_package_auxiliary_parts(content)
      end

      # Serialize an OOXML document part with standard encoding, single-line output.
      # All DOCX parts require standalone="yes" in the XML declaration for Word compatibility.
      def serialize_part(model)
        add_standalone(model.to_xml(DOCX_PART_OPTIONS.dup))
      end

      # Serialize package infrastructure (rels, content types) with declaration, single-line output
      def serialize_infrastructure(model)
        add_standalone(model.to_xml(DOCX_INFRA_OPTIONS.dup))
      end

      # Ensure the XML declaration includes standalone="yes".
      # lutaml-model omits this by default; Word's strict OPC validation requires it.
      def add_standalone(xml)
        xml.sub(
          %r{<\?xml version="1.0" encoding="UTF-8"\?>},
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
        )
      end

      private

      # Shared pattern: ensure a part has a content type override.
      # Idempotent — skips if already present. Relationships are owned
      # by the Reconciler (assembled from the IdAllocator), never by
      # the serializer. Part metadata comes from Ooxml::PartRegistry.
      def ensure_content_type(content_types, definition)
        ensure_override(content_types, definition.part_name,
                        definition.content_type)
      end

      # Legacy alias — calls ensure_content_type (same behavior)
      alias ensure_part_registered ensure_content_type

      def ensure_override(content_types, part_name, content_type)
        return if content_types.overrides.any? { |o| o.part_name == part_name }

        content_types.overrides << Uniword::ContentTypes::Override.new(
          part_name: part_name, content_type: content_type,
        )
      end

      # -- relationship injection, in injection order --

      def inject_media_parts(content, content_types, document_rels)
        inject_image_parts(content, content_types, document_rels)
        inject_chart_parts(content, content_types, document_rels)
      end

      def inject_data_parts(content_types, package_rels, document_rels)
        inject_bibliography(content_types, document_rels)
        inject_custom_properties(content_types, package_rels)
        inject_custom_xml(content_types)
        inject_header_footer_content_types(content_types)
      end

      def inject_support_parts(content_types, document_rels)
        inject_notes(content_types, document_rels)
        inject_comments(content_types, document_rels)
        inject_theme(content_types, document_rels)
        inject_numbering(content_types, document_rels)
        inject_embeddings(content_types, document_rels)
        inject_raw_part_content_types(content_types)
      end

      def inject_image_parts(content, content_types, _document_rels)
        return unless document&.image_parts && !document.image_parts.empty?

        image_parts = document.image_parts
        register_image_default_content_types(image_parts, content_types)
        image_parts.each_value do |part|
          content["word/#{part.target}"] = part.data
        end
      end

      def register_image_default_content_types(image_parts, content_types)
        image_parts.each_value do |part|
          ext = File.extname(part.target.to_s).delete(".")
          next if content_types.defaults.any? { |d| d.extension == ext }

          content_types.defaults << Uniword::ContentTypes::Default.new(
            extension: ext, content_type: part.content_type,
          )
        end
      end

      def inject_chart_parts(content, content_types, _document_rels)
        return unless document&.chart_parts && !document.chart_parts.empty?

        register_chart_content_type(content_types)
        document.chart_parts.each_value do |part|
          content["word/#{part.target}"] = part.xml
        end
      end

      def register_chart_content_type(content_types)
        return if content_types.overrides.any? { |o| o.part_name&.start_with?("/word/charts/") }

        chart = Ooxml::PartRegistry.find_by_key(:chart)
        content_types.overrides << Uniword::ContentTypes::Override.new(
          part_name: chart.part_name_for(n: 1), content_type: chart.content_type,
        )
      end

      def inject_bibliography(content_types, _document_rels)
        return unless document&.bibliography_sources

        ensure_content_type(content_types,
                            Ooxml::PartRegistry.find_by_key(:bibliography))
      end

      def inject_custom_properties(content_types, package_rels)
        return unless custom_properties && !custom_properties.properties.empty?

        definition = Ooxml::PartRegistry.find_by_key(:custom_properties)
        ensure_content_type(content_types, definition)
        register_custom_properties_relationship(package_rels, definition)
      end

      def register_custom_properties_relationship(package_rels, definition)
        return if package_rels.relationships.any? { |r| r.type.to_s.include?(definition.rel_type) }

        # The reconciler runs before injection; register the rId with
        # the allocator (single authority) and append the rel here.
        package_rels.relationships << custom_properties_relationship(definition)
      end

      def custom_properties_relationship(definition)
        Ooxml::Relationships::PackageRelationship.new(
          id: allocator.alloc_rid(target: definition.target, type: definition.rel_type,
                                  scope: :package),
          type: definition.rel_type,
          target: definition.target,
        )
      end

      def inject_custom_xml(content_types)
        return unless custom_xml_items && !custom_xml_items.empty?

        props = Ooxml::PartRegistry.find_by_key(:custom_xml_item_props)
        custom_xml_items.each do |item|
          ensure_override(content_types, props.part_name_for(index: item[:index]),
                          props.content_type)
        end
      end

      # Register content-type overrides for every header/footer part in
      # the unified store. Relationships and sectPr references are owned
      # by the Reconciler (single wiring implementation); the serializer
      # only ensures each emitted part has exactly one override.
      def inject_header_footer_content_types(content_types)
        parts = document&.header_footer_parts
        return unless parts && !parts.empty?

        parts.each do |part|
          next unless part.target

          ensure_override(content_types, "/word/#{part.target}", part.content_type)
        end
      end

      def inject_notes(content_types, _document_rels)
        if footnotes
          ensure_content_type(content_types,
                              Ooxml::PartRegistry.find_by_key(:footnotes))
        end

        return unless endnotes

        ensure_content_type(content_types,
                            Ooxml::PartRegistry.find_by_key(:endnotes))
      end

      def inject_theme(content_types, _document_rels)
        return unless theme

        ensure_content_type(content_types,
                            Ooxml::PartRegistry.find_by_key(:theme))
      end

      def inject_comments(content_types, _document_rels)
        return unless comments

        ensure_content_type(content_types,
                            Ooxml::PartRegistry.find_by_key(:comments))
      end

      def inject_numbering(content_types, _document_rels)
        return unless numbering

        ensure_content_type(content_types,
                            Ooxml::PartRegistry.find_by_key(:numbering))
      end

      def inject_embeddings(content_types, _document_rels)
        return unless embeddings && !embeddings.empty?

        ole = Ooxml::PartRegistry.find_by_key(:ole_object)
        embeddings.each_key do |target|
          ensure_override(content_types, "/word/#{target}", ole.content_type)
        end
      end

      # Content types for raw-carried parts. Source Overrides survive
      # reconciliation untouched (non-standard entries are preserved);
      # a part whose content type came from a Default entry needs an
      # Override once the reconciler rebuilds the standard Defaults.
      #
      # Raw parts always carry a non-nil content type: the loader
      # strips undeclared parts at load (default `:strip` policy), and
      # API-created raw parts without a content type are a programmer
      # error that the save-time gate catches as OPC-005.
      def inject_raw_part_content_types(content_types)
        raw_parts.each_value do |part|
          register_raw_part_content_type(content_types, part)
        end
      end

      def register_raw_part_content_type(content_types, part)
        return unless part.path && part.content_type
        return if default_covers_extension?(content_types, part.path)

        ensure_override(content_types, "/#{part.path}", part.content_type)
      end

      def default_covers_extension?(content_types, path)
        ext = File.extname(path)[1..]
        ext && content_types.defaults.any? { |d| d.extension == ext }
      end

      # -- serialization, in emission order --

      def serialize_package_core_parts(content, content_types, package_rels,
                                       document_rels)
        serialize_package_infrastructure(content, content_types, package_rels)
        serialize_document_properties(content)
        serialize_custom_xml_items(content)
        serialize_document_parts(content, document_rels)
        serialize_theme_parts(content)
      end

      def serialize_package_auxiliary_parts(content)
        serialize_notes_and_comments(content)
        serialize_header_footer_parts(content)
        serialize_embeddings(content)
        serialize_raw_parts(content)
      end

      # Emits a model-backed part when the model is present.
      def serialize_model_part(content, path, model)
        content[path] = serialize_part(model) if model
      end

      def serialize_infrastructure_part(content, path, model)
        content[path] = serialize_infrastructure(model) if model
      end

      def serialize_package_infrastructure(content, content_types, package_rels)
        serialize_infrastructure_part(content, "[Content_Types].xml", content_types)
        serialize_infrastructure_part(content, "_rels/.rels", package_rels)
      end

      def serialize_document_properties(content)
        serialize_model_part(content, "docProps/core.xml", core_properties)
        serialize_props_part(content, "docProps/app.xml", app_properties)
        serialize_props_part(content, "docProps/custom.xml", custom_properties)
      end

      # docProps serialize without namespace prefixes.
      def serialize_props_part(content, path, model)
        return unless model

        content[path] = add_standalone(model.to_xml(DOCX_PROPS_OPTIONS.dup))
      end

      def serialize_custom_xml_items(content)
        return unless custom_xml_items && !custom_xml_items.empty?

        custom_xml_items.each { |item| serialize_custom_xml_item(content, item) }
      end

      def serialize_custom_xml_item(content, item)
        idx = item[:index]
        content["customXml/item#{idx}.xml"] = item[:xml_content]
        if item[:props_xml]
          content["customXml/itemProps#{idx}.xml"] = item[:props_xml]
        end
        if item[:rels_xml]
          content["customXml/_rels/item#{idx}.xml.rels"] = item[:rels_xml]
        end
      end

      def serialize_document_parts(content, document_rels)
        serialize_model_part(content, "word/document.xml", document)
        serialize_model_part(content, "word/styles.xml", styles)
        serialize_model_part(content, "word/numbering.xml", numbering)
        serialize_model_part(content, "word/settings.xml", settings)
        serialize_infrastructure_part(content, "word/_rels/settings.xml.rels", settings_rels)
        serialize_model_part(content, "word/fontTable.xml", font_table)
        serialize_model_part(content, "word/webSettings.xml", web_settings)
        serialize_infrastructure_part(content, "word/_rels/document.xml.rels", document_rels)
      end

      def serialize_theme_parts(content)
        serialize_model_part(content, "word/theme/theme1.xml", theme)
        serialize_infrastructure_part(content, "word/theme/_rels/theme1.xml.rels", theme_rels)
      end

      def serialize_notes_and_comments(content)
        serialize_notes(content)
        serialize_model_part(content, "word/comments.xml", comments)
        if document&.bibliography_sources
          serialize_infrastructure_part(content, "word/sources.xml",
                                        document.bibliography_sources)
        end
      end

      def serialize_notes(content)
        serialize_model_part(content, "word/footnotes.xml", footnotes)
        serialize_model_part(content, "word/endnotes.xml", endnotes)
        serialize_infrastructure_part(content, "word/_rels/footnotes.xml.rels", footnotes_rels)
        serialize_infrastructure_part(content, "word/_rels/endnotes.xml.rels", endnotes_rels)
      end

      # Emit every header/footer part from the unified store: one part
      # file per part, headers before footers (historic emission order).
      def serialize_header_footer_parts(content)
        parts = document&.header_footer_parts
        return unless parts && !parts.empty?

        ordered_header_footer_parts(parts).each do |part|
          serialize_header_footer_part(content, part)
        end
      end

      def ordered_header_footer_parts(parts)
        parts.of_kind(:header) + parts.of_kind(:footer)
      end

      def serialize_header_footer_part(content, part)
        return unless part.target && part.content

        content["word/#{part.target}"] = serialize_part(part.serializable_content)
      end

      def serialize_embeddings(content)
        return unless embeddings && !embeddings.empty?

        embeddings.each do |target, part|
          content["word/#{target}"] = part.content
        end
      end

      # Emit raw-carried parts byte-for-byte. Model emission always
      # wins: raw claiming already excludes registry paths, and the
      # key guard makes double emission impossible by construction.
      def serialize_raw_parts(content)
        return if raw_parts.empty?

        raw_parts.each do |path, part|
          content[path] = part.content unless content.key?(path)
        end
      end
    end
  end
end
