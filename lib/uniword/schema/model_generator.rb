# frozen_string_literal: true

require "fileutils"

module Uniword
  module Schema
    # ModelGenerator generates lutaml-model classes from YAML schema definitions
    #
    # This generator creates complete, proper lutaml-model classes that follow
    # ALL architectural rules, especially Pattern 0 (attributes BEFORE xml blocks).
    #
    # @example Generate classes for WordProcessingML namespace
    #   generator = ModelGenerator.new('wordprocessingml')
    #   generator.generate_all
    class ModelGenerator
      attr_reader :schema_name, :namespace_info, :output_dir

      def initialize(schema_name, output_dir: nil)
        @schema_name = schema_name
        @loader = SchemaLoader.instance
        @namespace_info = @loader.namespace(schema_name)
        @output_dir = output_dir || File.join(__dir__, "../../generated",
                                              schema_name)
      end

      # Generate all classes for this schema
      #
      # @return [Hash] Map of element_name => generated_file_path
      def generate_all
        element_names = @loader.element_names(schema_name)

        # Ensure output directory exists
        FileUtils.mkdir_p(@output_dir)

        results = {}
        element_names.each do |element_name|
          file_path = generate_element_class(element_name)
          results[element_name] = file_path
        end

        results
      end

      # Generate a single element class
      #
      # @param element_name [String] Element XML tag name
      # @return [String] Path to generated file
      def generate_element_class(element_name)
        element_def = @loader.element_definition(schema_name, element_name)
        raise "Element '#{element_name}' not found in schema '#{schema_name}'" unless element_def

        # Ensure output directory exists
        FileUtils.mkdir_p(@output_dir)

        class_name = element_def["class_name"]
        file_name = underscore(class_name)
        file_path = File.join(@output_dir, "#{file_name}.rb")

        code = generate_class_code(element_name, element_def)
        File.write(file_path, code)

        file_path
      end

      # Generate complete class code
      #
      # @param element_name [String] XML element name
      # @param element_def [Hash] Element definition from schema
      # @return [String] Ruby class code
      def generate_class_code(element_name, element_def)
        class_name = element_def["class_name"]
        description = element_def["description"]
        attributes = element_def["attributes"] || []

        <<~RUBY
          # frozen_string_literal: true

          require 'lutaml/model'

          module Uniword
            module Generated
              module #{camelize(schema_name)}
                # #{description}
                #
                # Generated from OOXML schema: #{schema_name}.yml
                # Element: <#{@namespace_info['prefix']}:#{element_name}>
                class #{class_name} < Lutaml::Model::Serializable
          #{generate_attributes(attributes)}

          #{generate_xml_mapping(element_name, attributes)}
                end
              end
            end
          end
        RUBY
      end

      private

      # Generate attribute declarations
      # CRITICAL: These MUST come BEFORE xml mapping (Pattern 0)
      #
      # @param attributes [Array<Hash>] Attribute definitions
      # @return [String] Attribute declaration code
      def generate_attributes(attributes)
        return "" if attributes.empty?

        attributes.map { |attr| generate_attribute(attr) }.join("\n")
      end

      # Generate one attribute declaration
      #
      # @param attr [Hash] Attribute definition
      # @return [String] Attribute declaration code
      def generate_attribute(attr)
        attr_code = "          attribute :#{attr['name']}, " \
                    "#{attribute_type(attr['type'])}"
        attr_code += ", collection: true" if attr["collection"]
        attr_code += ", initialize_empty: true" if attr["collection"]
        if attr["values"]
          attr_code += ", values: %w[#{attr['values'].join(' ')}]"
        end
        attr_code += ", pattern: /#{attr['pattern']}/" if attr["pattern"]
        attr_code
      end

      # Normalize an attribute type from YAML to Ruby code
      # Primitive types become symbols (":string"), custom type class
      # names are passed through verbatim
      #
      # @param type [String, Symbol] Type from YAML attribute definition
      # @return [String] Ruby type expression
      def attribute_type(type)
        type = type.to_s
        return ":#{type.downcase}" if %w[String Integer].include?(type)
        return type if type.start_with?(":") || type.include?("::")

        ":#{type}"
      end

      # Generate XML mapping block
      # CRITICAL: This comes AFTER attributes (Pattern 0)
      #
      # @param element_name [String] XML element name
      # @param attributes [Array<Hash>] Attribute definitions
      # @return [String] XML mapping code
      def generate_xml_mapping(element_name, attributes)
        lines = xml_header_lines(element_name, attributes)
        lines.concat(attributes.flat_map { |attr| mapping_lines(attr) })
        lines << "          end"
        lines.join("\n")
      end

      def xml_header_lines(element_name, attributes)
        lines = [
          "          xml do",
          "            element '#{element_name}'",
          "            namespace '#{@namespace_info['uri']}', '#{@namespace_info['prefix']}'",
        ]
        lines << "            mixed_content" if has_nested_content?(attributes)
        lines << ""
        lines
      end

      def mapping_lines(attr)
        if attr["xml_attribute"]
          ["            map_attribute '#{attr['xml_name']}', to: :#{attr['name']}"]
        else
          map_line = "            map_element '#{attr['xml_name']}', to: :#{attr['name']}"
          map_line += ", render_nil: false" unless attr["required"]
          [map_line]
        end
      end

      # Check if element has nested content requiring mixed_content
      #
      # @param attributes [Array<Hash>] Attribute definitions
      # @return [Boolean] true if has nested elements
      def has_nested_content?(attributes)
        attributes.any? { |attr| attr["xml_name"] && !attr["xml_attribute"] }
      end

      # Convert CamelCase to snake_case
      #
      # @param str [String] CamelCase string
      # @return [String] snake_case string
      def underscore(str)
        str.gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2')
          .gsub(/([a-z\d])([A-Z])/, '\1_\2')
          .downcase
      end

      # Convert snake_case to CamelCase
      #
      # @param str [String] snake_case string
      # @return [String] CamelCase string
      def camelize(str)
        str.split("_").map(&:capitalize).join
      end
    end
  end
end
