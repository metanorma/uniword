# frozen_string_literal: true

require "nokogiri"

module Uniword
  module Ooxml
    module Schema
      # Schema-driven serializer for OOXML elements.
      #
      # Responsibility: Serialize ANY element to OOXML XML using schema definition.
      # Single Responsibility - element serialization only, schema-driven.
      #
      # Follows configuration over convention - serialization behavior
      # is defined by external YAML schema, not hardcoded logic.
      #
      # @example Serialize a paragraph
      #   serializer = ElementSerializer.new
      #   xml = serializer.serialize(paragraph)
      #
      # @example With custom schema
      #   schema = OoxmlSchema.load('custom_schema.yml')
      #   serializer = ElementSerializer.new(schema: schema)
      class ElementSerializer
        # Initialize element serializer
        #
        # @param schema [OoxmlSchema, nil] OOXML schema (loads default if nil)
        def initialize(schema: nil)
          @schema = schema || load_default_schema
        end

        # Serialize element to OOXML XML
        #
        # Uses schema definition to determine structure, attributes, children.
        #
        # @param element [Element] Element to serialize
        # @param options [Hash] Serialization options
        # @option options [Boolean] :pretty (false) Pretty print XML
        # @option options [Boolean] :standalone (true) Include XML declaration
        # @return [String] OOXML XML string
        # @raise [ArgumentError] if element has no schema definition
        #
        # @example Serialize paragraph
        #   xml = serializer.serialize(paragraph)
        #   # => "<w:p>...</w:p>"
        def serialize(element, options = {})
          validate_element(element)
          xml_str = if element.is_a?(Lutaml::Model::Serializable) && !options[:use_schema]
                      element.to_xml(pretty: options[:pretty])
                    else
                      serialize_via_schema(element, options)
                    end
          adjust_declaration(xml_str, options).strip
        end

        def serialize_via_schema(element, options)
          schema_def = @schema.definition_for(element.class)
          doc = Moxml.new.create_document
          root = serialize_element_to_node(doc, element, schema_def, options)
          doc.root = root
          options[:pretty] ? doc.to_xml(indent: 2) : root.to_xml
        end

        def adjust_declaration(xml_str, options)
          return prepend_declaration(xml_str) if options.fetch(:standalone, false)

          xml_str.sub(/<\?xml[^?]*\?>\n?/, "")
        end

        def prepend_declaration(xml_str)
          "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n#{xml_str}"
        end

        private

        # Load default OOXML schema
        #
        # @return [OoxmlSchema] Default schema
        def load_default_schema
          schema_path = File.expand_path(
            "../../../../config/ooxml/schema_main.yml", __dir__
          )
          OoxmlSchema.load(schema_path)
        end

        # Serialize element to Moxml node
        #
        # @param doc [Moxml::Document] XML document
        # @param element [Element] Element to serialize
        # @param schema_def [ElementDefinition] Schema definition
        # @param options [Hash] Serialization options
        # @return [Moxml::Element] Created node
        def serialize_element_to_node(doc, element, schema_def, options)
          # Create element node with namespace
          prefix = schema_def.prefix
          local_name = schema_def.local_name
          namespace_uri = @schema.namespace[:uri]

          node = doc.create_element(local_name)
          node.add_namespace(prefix, namespace_uri)

          # Serialize attributes according to schema
          serialize_attributes_to_node(node, element, schema_def)

          # Serialize children according to schema
          serialize_children_to_node(doc, node, element, schema_def, options)

          node
        end

        # Serialize element attributes to node
        #
        # @param node [Moxml::Element] Node to add attributes to
        # @param element [Element] Element with attributes
        # @param schema_def [ElementDefinition] Schema definition
        def serialize_attributes_to_node(node, element, schema_def)
          schema_def.attributes.each do |attr_def|
            value = get_attribute_value(element, attr_def)
            next if value.nil?

            assign_attribute(node, attr_def, value)
          end
        end

        def assign_attribute(node, attr_def, value)
          unless attr_def.valid_value?(value)
            raise ArgumentError,
                  "Invalid value for attribute #{attr_def.name}: #{value.inspect}"
          end

          node[attr_def.attribute_name] = attr_def.format_value(value)
        end

        # Serialize element children to node
        #
        # @param doc [Moxml::Document] XML document
        # @param node [Moxml::Element] Parent node
        # @param element [Element] Element with children
        # @param schema_def [ElementDefinition] Schema definition
        # @param options [Hash] Serialization options
        def serialize_children_to_node(doc, node, element, schema_def, options)
          schema_def.children.each do |child_def|
            children = get_child_elements(element, child_def)
            next if skip_child?(children, child_def)

            append_child_nodes(doc, node, children, child_def, options)
          end
        end

        def skip_child?(children, child_def)
          return false unless child_def.optional?

          children.nil? || (children.is_a?(Array) && children.empty?)
        end

        def append_child_nodes(doc, node, children, child_def, options)
          if child_def.multiple?
            Array(children).each do |child|
              append_child_node(doc, node, child, child_def, options)
            end
          elsif children
            append_child_node(doc, node, children, child_def, options)
          end
        end

        def append_child_node(doc, node, child, child_def, options)
          child_node = serialize_child_to_node(doc, child, child_def, options)
          node.add_child(child_node) if child_node
        end

        # Serialize a single child element to node
        #
        # @param doc [Moxml::Document] XML document
        # @param child [Element, Object] Child element or value
        # @param child_def [ChildDefinition] Child schema definition
        # @param options [Hash] Serialization options
        # @return [Moxml::Element, nil] Created node
        def serialize_child_to_node(doc, child, child_def, options)
          tag = child_tag(child_def)
          return create_namespaced_node(doc, tag) if child_def.presence_only?
          return build_content_node(doc, tag, child) if child.is_a?(String)
          return serialize_element_child(doc, child, tag, options) if child.is_a?(Uniword::Element)
          return serialize_model_child(doc, child, child_def, tag, options) if child.is_a?(Lutaml::Model::Serializable)

          build_other_child_node(doc, child, child_def, tag)
        end

        def build_other_child_node(doc, child, child_def, tag)
          return build_attribute_node(doc, child, child_def, tag) if child_def.has_attributes?
          return build_content_node(doc, tag, child.to_s) if child

          nil
        end

        def child_tag(child_def)
          parts = child_def.tag.split(":")
          prefix = parts.length > 1 ? parts.first : "w"
          [prefix, parts.last]
        end

        def namespace_uri
          @schema.namespace[:uri]
        end

        def create_namespaced_node(doc, tag)
          prefix, local_name = tag
          node = doc.create_element(local_name)
          node.add_namespace(prefix, namespace_uri)
          node
        end

        def build_content_node(doc, tag, content)
          node = create_namespaced_node(doc, tag)
          node.content = content
          node
        end

        def build_attribute_node(doc, child, child_def, tag)
          node = create_namespaced_node(doc, tag)
          add_attributes_to_node(node, child, child_def)
          node
        end

        def serialize_element_child(doc, child, tag, options)
          if child.instance_of?(::Uniword::TextElement) && child.is_a?(Uniword::TextElement)
            build_text_element_node(doc, tag, child)
          else
            child_schema_def = @schema.definition_for(child.class)
            serialize_element_to_node(doc, child, child_schema_def, options)
          end
        end

        def build_text_element_node(doc, tag, child)
          node = create_namespaced_node(doc, tag)
          node.content = child.content.to_s if child.content
          node
        end

        def serialize_model_child(doc, child, child_def, tag, options)
          if @schema.has_element?(child.class)
            child_schema_def = @schema.definition_for(child.class)
            serialize_element_to_node(doc, child, child_schema_def, options)
          else
            node = create_namespaced_node(doc, tag)
            add_attributes_to_node(node, child, child_def) if child_def.has_attributes?
            node
          end
        end

        def add_attributes_to_node(node, child, child_def)
          child_def.attributes.each do |attr_config|
            attr_def = AttributeDefinition.new(attr_config)
            value = get_attribute_value(child, attr_def)
            next unless value

            node[attr_def.attribute_name] = attr_def.format_value(value)
          end
        end

        # Get attribute value from element
        #
        # @param element [Element] Element object
        # @param attr_def [AttributeDefinition] Attribute definition
        # @return [Object, nil] Attribute value
        def get_attribute_value(element, attr_def)
          property_name = attr_def.property_name

          # Schema-driven read: the model's declared attributes are the
          # allowlist, and the value is fetched through the model's
          # public method table. The property_name comes from the schema
          # definition, not user input.
          if element.is_a?(Lutaml::Model::Serializable) && element.class.attributes.key?(property_name)
            element.method(property_name).call
          elsif element.is_a?(Hash) && element.key?(property_name)
            element[property_name]
          end
        end

        # Get child elements from parent element
        #
        # @param element [Element] Parent element
        # @param child_def [ChildDefinition] Child definition
        # @return [Element, Array<Element>, nil] Child element(s)
        def get_child_elements(element, child_def)
          property_name = child_def.property_name

          # Schema-driven read via the model's public method table,
          # guarded by the declared attribute names.
          if element.is_a?(Lutaml::Model::Serializable) && element.class.attributes.key?(property_name)
            element.method(property_name).call
          elsif element.is_a?(Hash) && element.key?(property_name)
            element[property_name]
          end
        end

        # Validate element
        #
        # @param element [Object] Object to validate
        # @raise [ArgumentError] if not a valid element
        def validate_element(element)
          return if element.is_a?(Lutaml::Model::Serializable)

          raise ArgumentError,
                "Element must respond to #to_xml, got #{element.class}"
        end
      end
    end
  end
end
