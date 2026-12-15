# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Wordprocessingml
    # Paragraph formatting properties
    #
    # Represents w:pPr element containing paragraph-level formatting.
    # Used in StyleSets and document paragraph elements.
    class ParagraphProperties < Lutaml::Model::Serializable
      include YamlWriter

      # Pattern 0: ATTRIBUTES FIRST, then XML mappings

      # Simple element attributes (OOXML w:val attributes stored in
      # wrapper objects)
      # w:pStyle w:val="..." (style ID references; multiple tolerated)
      attribute :style, Properties::StyleReference, collection: true
      # w:jc w:val="..." (alignment value)
      attribute :alignment, Properties::Alignment

      # Simple element wrapper objects
      attribute :outline_level, Properties::OutlineLevel
      attribute :numbering_properties, Properties::NumberingProperties

      # Complex spacing objects. Word can emit more than one w:spacing in a
      # single w:pPr, so this is a collection.
      attribute :spacing, Properties::Spacing, collection: true

      # Complex indentation object
      attribute :indentation, Properties::Indentation

      # Complex borders object
      attribute :borders, Properties::Borders

      # Complex tabs object
      attribute :tabs, Properties::Tabs

      # Complex shading object
      attribute :shading, Properties::Shading

      # Run properties (for pPr/rPr)
      attribute :run_properties, RunProperties

      # Flat spacing attributes - use spacing object for XML, these for flat API
      # Note: These shadow the convenience methods below - use spacing.line/line_rule for XML
      attribute :spacing_before, :integer
      attribute :spacing_after, :integer
      attribute :line_spacing, :float # Flat attribute for simple API (supports 1.5, 2.0, etc.)
      attribute :line_rule, :string # Flat attribute for simple API

      # Flat indentation attributes (for parser compatibility)
      attribute :indent_left, :integer
      attribute :indent_right, :integer
      attribute :indent_first_line, :integer

      # Numbering
      attribute :num_id, :integer
      attribute :ilvl, :integer # Numbering level (0-8)

      # Keep together options (wrapper objects - use _wrapper suffix for internal storage)
      attribute :keep_next_wrapper, Properties::KeepNext
      attribute :keep_lines_wrapper, Properties::KeepLines
      attribute :page_break_before_wrapper, Properties::PageBreakBefore
      attribute :widow_control_wrapper, Properties::WidowControl

      # Spacing options
      attribute :contextual_spacing, Properties::ContextualSpacing

      # w:suppressLineNumbers and w:bidi are ST_OnOff elements, not plain
      # booleans. Declared as :boolean they read "" for every spelling, so an
      # explicitly-off flag was indistinguishable from an on one, and a
      # parsed element was dropped on the way back out.
      attribute :suppress_line_numbers_wrapper, Properties::SuppressLineNumbers

      # Bidirectional text
      attribute :bidirectional_wrapper, Properties::Bidi

      # East Asian typography
      attribute :auto_space_de, Properties::AutoSpaceDE
      attribute :auto_space_dn, Properties::AutoSpaceDN

      # Right indent adjustment
      attribute :adjust_right_ind, Properties::AdjustRightInd

      # Section properties (for paragraph-level section breaks)
      attribute :section_properties, SectionProperties

      # Shading (background color)
      attribute :shading_fill, :string      # RGB hex color
      attribute :shading_color, :string     # Pattern color
      attribute :shading_type, :string      # clear, solid, etc.

      # YAML mappings for flat YAML structure (StyleSet compatibility)
      # The YAML uses flat attributes like spacing_before, spacing_after, alignment, etc.
      # which match the flat attributes defined in this class.
      yaml do
        map "style", with: { from: :yaml_style_from, to: :yaml_style_to }
        map "alignment",
            with: { from: :yaml_alignment_from, to: :yaml_alignment_to }
        map "spacing_before", to: :spacing_before
        map "spacing_after", to: :spacing_after
        map "line_spacing", to: :line_spacing
        map "line_rule", to: :line_rule
        map "keep_next",
            with: { from: :yaml_keep_next_from, to: :yaml_keep_next_to }
        map "keep_lines",
            with: { from: :yaml_keep_lines_from, to: :yaml_keep_lines_to }
        map "page_break_before",
            with: { from: :yaml_page_break_before_from,
                    to: :yaml_page_break_before_to }
        map "outline_level",
            with: { from: :yaml_outline_level_from, to: :yaml_outline_level_to }
        map "suppress_line_numbers",
            with: { from: :yaml_suppress_line_numbers_from,
                    to: :yaml_suppress_line_numbers_to }
        map "contextual_spacing",
            with: { from: :yaml_contextual_spacing_from,
                    to: :yaml_contextual_spacing_to }
        map "bidirectional",
            with: { from: :yaml_bidirectional_from,
                    to: :yaml_bidirectional_to }
        map "indent_left", to: :indent_left
        map "indent_right", to: :indent_right
        map "indent_first_line", to: :indent_first_line
        map "widow_control",
            with: { from: :yaml_widow_control_from, to: :yaml_widow_control_to }
      end

      # YAML transform methods (instance methods called by lutaml-model's
      # `with:` transform mechanism). Every writer assigns through
      # YamlWriter#yaml_put; see that module for why.

      def yaml_style_from(instance, value)
        if value
          instance.style = [
            Properties::StyleReference.new(value: value),
          ]
        end
      end

      def yaml_style_to(instance, doc)
        yaml_put(doc, "style", Array(instance.style).first&.value)
      end

      def yaml_alignment_from(instance, value)
        instance.alignment = Properties::Alignment.new(value: value) if value
      end

      def yaml_alignment_to(instance, doc)
        yaml_put(doc, "alignment", instance.alignment&.value)
      end

      def yaml_keep_next_from(instance, value)
        instance.keep_next_wrapper = Properties::KeepNext.new(value: value) unless value.nil?
      end

      # Toggles read through BooleanElement#on?, the same reading the XML and
      # predicate consumers get, so w:val="0" and w:val="off" stay off.
      def yaml_keep_next_to(instance, doc)
        yaml_put(doc, "keep_next", instance.keep_next_wrapper&.on?)
      end

      def yaml_keep_lines_from(instance, value)
        instance.keep_lines_wrapper = Properties::KeepLines.new(value: value) unless value.nil?
      end

      def yaml_keep_lines_to(instance, doc)
        yaml_put(doc, "keep_lines", instance.keep_lines_wrapper&.on?)
      end

      def yaml_outline_level_from(instance, value)
        instance.outline_level = Properties::OutlineLevel.new(value: value.to_i) if value
      end

      def yaml_outline_level_to(instance, doc)
        yaml_put(doc, "outline_level", instance.outline_level&.value)
      end

      def yaml_contextual_spacing_from(instance, value)
        return if value.nil?

        instance.contextual_spacing = Properties::ContextualSpacing.new(value: value)
      end

      def yaml_contextual_spacing_to(instance, doc)
        yaml_put(doc, "contextual_spacing", instance.contextual_spacing&.on?)
      end

      def yaml_page_break_before_from(instance, value)
        return if value.nil?

        instance.page_break_before_wrapper = Properties::PageBreakBefore.new(value: value)
      end

      def yaml_page_break_before_to(instance, doc)
        yaml_put(doc, "page_break_before",
                 instance.page_break_before_wrapper&.on?)
      end

      def yaml_widow_control_from(instance, value)
        return if value.nil?

        instance.widow_control_wrapper = Properties::WidowControl.new(value: value)
      end

      def yaml_widow_control_to(instance, doc)
        yaml_put(doc, "widow_control", instance.widow_control_wrapper&.on?)
      end

      def yaml_suppress_line_numbers_from(instance, value)
        return if value.nil?

        instance.suppress_line_numbers_wrapper =
          Properties::SuppressLineNumbers.new(value: value)
      end

      def yaml_suppress_line_numbers_to(instance, doc)
        yaml_put(doc, "suppress_line_numbers",
                 instance.suppress_line_numbers_wrapper&.on?)
      end

      def yaml_bidirectional_from(instance, value)
        return if value.nil?

        instance.bidirectional_wrapper = Properties::Bidi.new(value: value)
      end

      def yaml_bidirectional_to(instance, doc)
        yaml_put(doc, "bidirectional", instance.bidirectional_wrapper&.on?)
      end

      # Is line numbering suppressed for this paragraph?
      #
      # @return [Boolean] false when w:suppressLineNumbers is absent or off
      def suppress_line_numbers
        suppress_line_numbers_wrapper&.on? || false
      end

      # Does this paragraph run right-to-left?
      #
      # @return [Boolean] false when w:bidi is absent or off
      def bidirectional
        bidirectional_wrapper&.on? || false
      end

      # XML mappings come AFTER attributes
      xml do
        element "pPr"
        namespace Uniword::Ooxml::Namespaces::WordProcessingML
        mixed_content

        # Style reference - maps w:pStyle w:val="..." to style attribute
        map_element "pStyle", to: :style, render_nil: false

        # Keep options (only render if true)
        map_element "keepNext", to: :keep_next_wrapper, render_nil: false,
                                render_default: false
        map_element "keepLines", to: :keep_lines_wrapper, render_nil: false,
                                 render_default: false
        map_element "pageBreakBefore", to: :page_break_before_wrapper, render_nil: false,
                                       render_default: false
        map_element "widowControl", to: :widow_control_wrapper, render_nil: false,
                                    render_default: false

        # Numbering properties (wrapped in w:numPr)
        map_element "numPr", to: :numbering_properties, render_nil: false

        # Suppress line numbers (only render if present)
        map_element "suppressLineNumbers", to: :suppress_line_numbers_wrapper,
                                           render_nil: false,
                                           render_default: false

        # Borders (complex object)
        map_element "pBdr", to: :borders, render_nil: false

        # Shading (complex object)
        map_element "shd", to: :shading, render_nil: false

        # Tabs (complex object - collection)
        map_element "tabs", to: :tabs, render_nil: false

        # East Asian typography
        map_element "autoSpaceDE", to: :auto_space_de, render_nil: false,
                                   render_default: false
        map_element "autoSpaceDN", to: :auto_space_dn, render_nil: false,
                                   render_default: false

        # Bidirectional (only render if present)
        map_element "bidi", to: :bidirectional_wrapper, render_nil: false,
                            render_default: false

        # Right indent adjustment
        map_element "adjustRightInd", to: :adjust_right_ind, render_nil: false,
                                      render_default: false

        # Spacing (complex object - WORKS)
        map_element "spacing", to: :spacing, render_nil: false

        # Indentation (complex object)
        map_element "ind", to: :indentation, render_nil: false

        # Contextual spacing (only render if true)
        map_element "contextualSpacing", to: :contextual_spacing, render_nil: false,
                                         render_default: false

        # Alignment - maps w:jc w:val="..." to alignment attribute
        map_element "jc", to: :alignment, render_nil: false

        # Outline level (wrapper object)
        map_element "outlineLvl", to: :outline_level, render_nil: false

        # Run properties (for pPr/rPr - style overrides)
        map_element "rPr", to: :run_properties, render_nil: false

        # Section properties (paragraph-level section breaks)
        map_element "sectPr", to: :section_properties, render_nil: false
      end

      WRAPPER_ATTRIBUTE_KEYS = %i[keep_next keep_lines page_break_before
                                  widow_control suppress_line_numbers
                                  bidirectional style].freeze

      # Initialize with defaults and handle convenience attributes
      def initialize(attrs = {})
        wrapper_values = extract_wrapper_values(attrs)
        super
        apply_wrapper_values(wrapper_values)
        convert_flat_attributes!
      end

      def extract_wrapper_values(attrs)
        WRAPPER_ATTRIBUTE_KEYS.to_h { |key| [key, attrs.delete(key)] }
      end

      def apply_wrapper_values(values)
        apply_truthy_wrappers(values)
        apply_non_nil_wrappers(values)
        self.style = values[:style] if values[:style]
      end

      def apply_truthy_wrappers(values)
        if values[:keep_next]
          self.keep_next_wrapper = Properties::KeepNext.new(value: values[:keep_next])
        end
        if values[:keep_lines]
          self.keep_lines_wrapper = Properties::KeepLines.new(value: values[:keep_lines])
        end
        return unless values[:page_break_before]

        self.page_break_before_wrapper =
          Properties::PageBreakBefore.new(value: values[:page_break_before])
      end

      def apply_non_nil_wrappers(values)
        apply_widow_control(values[:widow_control])
        apply_suppress_line_numbers(values[:suppress_line_numbers])
        apply_bidirectional(values[:bidirectional])
      end

      def apply_widow_control(value)
        return if value.nil?

        self.widow_control_wrapper = Properties::WidowControl.new(value: value)
      end

      def apply_suppress_line_numbers(value)
        return if value.nil?

        self.suppress_line_numbers_wrapper = Properties::SuppressLineNumbers.new(value: value)
      end

      def apply_bidirectional(value)
        return if value.nil?

        self.bidirectional_wrapper = Properties::Bidi.new(value: value)
      end

      # First w:spacing entry, appending one when absent
      #
      # Word can emit more than one w:spacing inside a single w:pPr, so the
      # attribute is a collection. Callers setting individual spacing fields
      # want the first entry.
      #
      # Each field named in +clearing+ is dropped from the later entries. A
      # value written into the first entry while a later one still carries its
      # own would emit two contradictory values, and a last-wins reader keeps
      # the stale one.
      #
      # @param clearing [Array<Symbol>] fields the caller is about to write
      # @return [Properties::Spacing] the first spacing entry
      def ensure_spacing(*clearing)
        entries = Array(spacing)
        if entries.empty?
          entries = [Properties::Spacing.new]
          self.spacing = entries
        end

        clear_spacing_fields(entries.drop(1), clearing)
        entries.first
      end

      def clear_spacing_fields(stale_entries, fields)
        stale_entries.each do |stale|
          fields.each { |field| clear_spacing_field(stale, field) }
        end
      end

      def clear_spacing_field(stale, field)
        case field
        when :before then stale.before = nil
        when :after then stale.after = nil
        when :line then stale.line = nil
        when :line_rule then stale.line_rule = nil
        end
      end

      # Convert flat convenience attributes to proper wrapper objects
      # This handles cases like ParagraphProperties.new(spacing_before: 120)
      # where the flat attribute is set but the wrapper object is not
      def convert_flat_attributes!
        convert_alignment_attribute
        convert_spacing_attributes
        convert_indentation_attributes
        convert_run_properties_attribute
      end

      def convert_alignment_attribute
        return unless @alignment.is_a?(String)

        self.alignment = Properties::Alignment.new(value: @alignment)
      end

      def convert_spacing_attributes
        return unless flat_spacing_present?
        return unless Array(@spacing).empty?

        self.spacing = [build_spacing_entry]
      end

      def flat_spacing_present?
        @spacing_before || @spacing_after || @line_spacing || @line_rule
      end

      def build_spacing_entry
        entry = Properties::Spacing.new
        entry.before = @spacing_before if @spacing_before
        entry.after = @spacing_after if @spacing_after
        entry.line = @line_spacing.to_i if @line_spacing
        entry.line_rule = @line_rule if @line_rule
        entry
      end

      def convert_indentation_attributes
        return unless flat_indentation_present? && !@indentation

        self.indentation = Properties::Indentation.new
        indentation.left = @indent_left if @indent_left
        indentation.right = @indent_right if @indent_right
        indentation.first_line = @indent_first_line if @indent_first_line
      end

      def flat_indentation_present?
        @indent_left || @indent_right || @indent_first_line
      end

      def convert_run_properties_attribute
        return unless run_properties_hash?

        rp = RunProperties.new
        apply_run_properties(rp)
        @run_properties = rp
      end

      def run_properties_hash?
        @run_properties && !@run_properties.is_a?(RunProperties)
      end

      def apply_run_properties(run_props)
        apply_run_property_styles(run_props)
        apply_run_property_font(run_props)
      end

      def apply_run_property_styles(run_props)
        run_props.bold = @run_properties[:bold] if @run_properties[:bold]
        run_props.italic = @run_properties[:italic] if @run_properties[:italic]
        run_props.underline = @run_properties[:underline] if @run_properties[:underline]
      end

      def apply_run_property_font(run_props)
        run_props.color = @run_properties[:color] if @run_properties[:color]
        run_props.font = @run_properties[:font] if @run_properties[:font]
        run_props.size = @run_properties[:size] if @run_properties[:size]
      end
    end
  end
end
