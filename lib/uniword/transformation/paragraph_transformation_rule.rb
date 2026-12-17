# frozen_string_literal: true

module Uniword
  module Transformation
    # Transformation rule for Paragraph elements.
    #
    # Responsibility: Transform Paragraph objects between DOCX and MHTML formats.
    # Single Responsibility - handles only Paragraph transformations.
    #
    # Transformations handle format-specific property conversions:
    # - DOCX → MHTML: Convert OOXML properties to CSS-compatible properties
    # - MHTML → DOCX: Convert CSS properties to OOXML properties
    #
    # @example Transform DOCX paragraph to MHTML
    #   rule = ParagraphTransformationRule.new(source_format: :docx, target_format: :mhtml)
    #   mhtml_para = rule.transform(docx_para)
    class ParagraphTransformationRule < TransformationRule
      PROPERTY_ATTRIBUTES = %i[
        alignment spacing_before spacing_after line_spacing line_rule
        indent_left indent_right indent_first_line style num_id ilvl
        keep_next_wrapper keep_lines_wrapper page_break_before_wrapper
        outline_level
      ].freeze

      # Check if this rule matches the transformation request
      #
      # @param element_type [Class] The element class
      # @param source_format [Symbol] Source format
      # @param target_format [Symbol] Target format
      # @return [Boolean] true if matches
      def matches?(element_type:, source_format:, target_format:)
        element_type == Paragraph &&
          source_format == @source_format &&
          target_format == @target_format
      end

      # Transform a paragraph from source format to target format
      #
      # Creates new Paragraph with adapted properties and transformed runs.
      #
      # @param source_para [Paragraph] Source paragraph
      # @return [Paragraph] Transformed paragraph
      # @raise [ArgumentError] if source_para is not a Paragraph
      def transform(source_para)
        validate_element_type(source_para, Paragraph)

        target_para = Paragraph.new

        # Transform properties based on format direction
        transform_properties(source_para, target_para)

        # Transform runs (delegate to RunTransformationRule)
        transform_runs(source_para, target_para)

        target_para
      end

      private

      # Transform paragraph properties
      #
      # @param source [Paragraph] Source paragraph
      # @param target [Paragraph] Target paragraph
      def transform_properties(source, target)
        return unless source.properties

        if @source_format == :docx && @target_format == :mhtml
          transform_properties_docx_to_mhtml(source.properties, target)
        elsif @source_format == :mhtml && @target_format == :docx
          transform_properties_mhtml_to_docx(source.properties, target)
        else
          # Same format - direct copy
          copy_properties(source.properties, target)
        end
      end

      # Transform DOCX paragraph properties to MHTML format
      #
      # @param source_props [Wordprocessingml::ParagraphProperties] Source properties
      # @param target_para [Paragraph] Target paragraph
      def transform_properties_docx_to_mhtml(source_props, target_para)
        target_para.properties = Wordprocessingml::ParagraphProperties.new(
          **property_attributes(source_props),
        )
      end

      # Transform MHTML paragraph properties to DOCX format
      #
      # @param source_props [Wordprocessingml::ParagraphProperties] Source properties
      # @param target_para [Paragraph] Target paragraph
      def transform_properties_mhtml_to_docx(source_props, target_para)
        # Same transformation as docx_to_mhtml since both use same model
        # In future, could handle CSS-specific transformations here
        transform_properties_docx_to_mhtml(source_props, target_para)
      end

      # Copy properties directly (same format)
      #
      # @param source_props [Wordprocessingml::ParagraphProperties] Source properties
      # @param target_para [Paragraph] Target paragraph
      def copy_properties(source_props, target_para)
        target_para.properties = Wordprocessingml::ParagraphProperties.new(
          **property_attributes(source_props),
        )
      end

      def property_attributes(source_props)
        PROPERTY_ATTRIBUTES.to_h do |attr|
          [attr, source_props.method(attr).call]
        end
      end

      # Transform runs from source to target paragraph
      #
      # @param source [Paragraph] Source paragraph
      # @param target [Paragraph] Target paragraph
      def transform_runs(source, target)
        run_rule = RunTransformationRule.new(
          source_format: @source_format,
          target_format: @target_format,
        )

        source.runs.each do |source_run|
          target.runs << transform_run(source_run, run_rule)
        end
      end

      def transform_run(source_run, run_rule)
        rule = rule_for(source_run) || run_rule
        rule.transform(source_run)
      end

      def rule_for(source_run)
        rule_class = transformation_rule_class(source_run)
        return nil unless rule_class

        rule_class.new(source_format: @source_format, target_format: @target_format)
      end

      def transformation_rule_class(source_run)
        return ImageTransformationRule if source_run.is_a?(Image)
        return HyperlinkTransformationRule if source_run.is_a?(Hyperlink)

        nil
      end
    end
  end
end
