# frozen_string_literal: true

module Uniword
  module Wordprocessingml
    # Manages document-level style configuration
    # Responsibility: Registry and factory for document styles
    #
    # This class maintains the collection of all styles in a document,
    # provides access to styles by ID or name, and generates default styles.
    class StylesConfiguration < Lutaml::Model::Serializable
      # Pattern 0: ATTRIBUTES FIRST
      # Collection of all styles
      attribute :mc_ignorable, Uniword::Ooxml::Types::McIgnorable
      attribute :doc_defaults, DocDefaults
      attribute :latent_styles, LatentStyles
      attribute :styles, Style, collection: true, initialize_empty: true

      # OOXML namespace configuration
      xml do
        element "styles"
        namespace Ooxml::Namespaces::WordProcessingML

        # Force mc: namespace declaration on root element
        namespace_scope [
          { namespace: Uniword::Ooxml::Namespaces::MarkupCompatibility,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Relationships,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2010, declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2012, declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2010Drawing,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2018Cex,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2016Cid,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2018, declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2023Du,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2020SdtDataHash,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2024SdtFormatLock,
            declare: :always },
          { namespace: Uniword::Ooxml::Namespaces::Word2015Symex,
            declare: :always },
        ]

        # Map mc:Ignorable attribute
        map_attribute "Ignorable", to: :mc_ignorable, render_nil: false

        # Map docDefaults and latentStyles
        map_element "docDefaults", to: :doc_defaults, render_nil: false
        map_element "latentStyles", to: :latent_styles, render_nil: false
        # Map style elements
        map_element "style", to: :styles
      end

      # Attribute converters from Ruby-style names to camelCase model
      # attributes, wrapping plain values in the proper type objects.
      STYLE_ATTRIBUTE_CONVERTERS = {
        based_on: [:basedOn, BasedOn],
        next_style: [:nextStyle, Next],
        link: [:link, Link],
        ui_priority: [:uiPriority, UiPriority],
        quick_format: [:qFormat, Properties::QuickFormat],
      }.freeze
      Ractor.make_shareable(STYLE_ATTRIBUTE_CONVERTERS)

      # Initialize with optional default styles
      #
      # @param attributes [Hash] Configuration attributes
      def initialize(attributes = {})
        include_defaults = attributes.delete(:include_defaults) != false
        super
        add_default_styles if include_defaults && styles.empty?
      end

      # Add a style to the configuration
      #
      # @param style [Style] The style to add
      # @return [Style] The added style
      # @raise [ArgumentError] if style with same ID already exists
      def add_style(style, allow_overwrite: false)
        validate_style!(style)
        replace_existing_style(style, allow_overwrite) if style_by_id(style.id)
        styles << style

        style
      end

      # Remove a style by ID
      #
      # @param id [String] The style ID
      # @return [Style, nil] The removed style, or nil if not found
      def remove_style(id)
        style = style_by_id(id)
        return nil unless style

        styles.delete(style)
        style
      end

      # Find a style by ID
      #
      # @param id [String] The style ID
      # @return [Style, nil] The style, or nil if not found
      def style_by_id(id)
        styles.find { |s| s.id == id }
      end

      # Find a style by name
      #
      # @param name [String] The style name
      # @return [Style, nil] The style, or nil if not found
      def style_by_name(name)
        styles.find { |s| s.style_name == name || s.name&.val == name }
      end

      # Find a style by ID or name
      #
      # @param id_or_name [String] The style ID or name
      # @return [Style, nil] The style, or nil if not found
      def style(id_or_name)
        style_by_id(id_or_name) || style_by_name(id_or_name)
      end

      # Get all paragraph styles
      #
      # @return [Array<ParagraphStyle>] Paragraph styles
      def paragraph_styles
        styles.select(&:paragraph_style?)
      end

      # Get all character styles
      #
      # @return [Array<CharacterStyle>] Character styles
      def character_styles
        styles.select(&:character_style?)
      end

      # Get all default styles
      #
      # @return [Array<Style>] Default styles
      def default_styles
        styles.select(&:default)
      end

      # Get all custom styles
      #
      # @return [Array<Style>] Custom styles
      def custom_styles
        styles.select(&:custom?)
      end

      # Get the number of styles
      #
      # @return [Integer] Number of styles
      def count
        styles.size
      end

      # Check if configuration has any styles
      #
      # @return [Boolean] true if empty
      def empty?
        styles.empty?
      end

      # Check if a style with the given ID exists
      #
      # @param style_id [String] The style ID to check
      # @return [Boolean] true if style exists
      def style_exists?(style_id)
        !style_by_id(style_id).nil?
      end

      # Find a style by ID (alias for clarity)
      #
      # @param style_id [String] The style ID
      # @return [Style, nil] The style, or nil if not found
      def find_by_id(style_id)
        style_by_id(style_id)
      end

      # Add default styles required by Word
      #
      # @return [void]
      def add_default_styles
        add_style(ParagraphStyle.normal) unless style_by_id("Normal")
        add_style(CharacterStyle.default_char) unless style_by_id("DefaultParagraphFont")
        add_heading_styles
        add_style(CharacterStyle.emphasis) unless style_by_id("Emphasis")
        add_style(CharacterStyle.strong) unless style_by_id("Strong")
      end

      # Create a custom paragraph style
      #
      # @param id [String] Style ID
      # @param name [String] Style name
      # @param attributes [Hash] Style attributes
      # @return [Style] The created style
      def create_paragraph_style(id, name, **attributes)
        convert_style_attributes(attributes)
        convert_run_properties_attribute(attributes)
        add_custom_style(id, name, "paragraph", attributes)
      end

      # Create a custom character style
      #
      # @param id [String] Style ID
      # @param name [String] Style name
      # @param attributes [Hash] Style attributes
      # @return [Style] The created style
      def create_character_style(id, name, **attributes)
        convert_style_attributes(attributes)
        add_custom_style(id, name, "character", attributes)
      end

      # Add a paragraph style (alias for add_style with type check)
      # TEMPORARY: Type checking disabled for v2.0
      def add_paragraph_style(style, allow_overwrite: true)
        add_style(style, allow_overwrite: allow_overwrite)
      end

      # Add a character style (alias for add_style with type check)
      # TEMPORARY: Type checking disabled for v2.0
      def add_character_style(style, allow_overwrite: true)
        add_style(style, allow_overwrite: allow_overwrite)
      end

      # Validate all styles
      #
      # @return [Boolean] true if all styles are valid
      def valid?
        styles.all?(&:valid?)
      end

      # Resolve style inheritance chain
      # Returns the effective style properties by following basedOn chain
      #
      # @param style_id [String] The style ID to resolve
      # @return [Hash] Merged properties from inheritance chain
      def resolve_inheritance(style_id)
        style = style_by_id(style_id)
        return {} unless style

        style.effective_properties(self)
      end

      # Import styles from another document
      #
      # @param source_document [Document] The source document
      # @return [void]
      def import_from_document(source_document)
        source_document.styles_configuration.styles.each do |style|
          add_style(style.dup) unless style_exists?(style.id)
        end
      end

      # Export all styles (creates deep copies)
      #
      # @return [Array<Style>] Array of duplicated styles
      def export_styles
        styles.map(&:dup)
      end

      # Merge styles from another configuration
      #
      # @param other_config [StylesConfiguration] The configuration to merge from
      # @param conflict_resolution [Symbol] How to handle conflicts
      #   - :keep_existing (default) - Keep existing style, ignore imported
      #   - :replace - Replace existing with imported
      #   - :rename - Keep both, rename imported with "_imported" suffix
      # @return [void]
      def merge(other_config, conflict_resolution: :keep_existing)
        other_config.styles.each do |style|
          merge_style(style, conflict_resolution)
        end
      end

      private

      def validate_style!(style)
        unless style.is_a?(Style)
          raise ArgumentError, "Style must be a Style instance"
        end
        return unless style.id.to_s.strip.empty?

        raise ArgumentError, "Style must have a non-empty ID"
      end

      def replace_existing_style(style, allow_overwrite)
        unless allow_overwrite
          raise ArgumentError,
                "Style with ID '#{style.id}' already exists"
        end

        remove_style(style.id)
      end

      def add_heading_styles
        (1..9).each do |level|
          add_style(ParagraphStyle.heading(level)) unless style_by_id("Heading#{level}")
        end
      end

      def convert_style_attributes(attributes)
        STYLE_ATTRIBUTE_CONVERTERS.each do |key, (target, klass)|
          next unless attributes.key?(key)

          val = attributes.delete(key)
          attributes[target] = klass.new(val: val) if val
        end
      end

      def convert_run_properties_attribute(attributes)
        if attributes.key?(:run_properties)
          val = attributes.delete(:run_properties)
          attributes[:rPr] = val if val
        end
      end

      def add_custom_style(id, name, type, attributes)
        style = Style.new(
          styleId: id,
          name: StyleName.new(val: name),
          customStyle: true,
          type: type,
          **attributes,
        )
        add_style(style)
        style
      end

      def merge_style(style, conflict_resolution)
        return add_style(style.dup) unless style_exists?(style.id)
        return nil if conflict_resolution == :keep_existing

        replace_conflicting_style(style, conflict_resolution)
      end

      def replace_conflicting_style(style, conflict_resolution)
        case conflict_resolution
        when :replace
          remove_style(style.id)
          add_style(style.dup)
        when :rename
          rename_style(style)
        else
          raise ArgumentError,
                "Invalid conflict_resolution: #{conflict_resolution}"
        end
      end

      def rename_style(style)
        new_style = style.dup
        new_style.styleId = "#{style.id}_imported"
        add_style(new_style)
      end
    end
  end
end
