# frozen_string_literal: true

module Uniword
  module Diff
    # Compares two DocumentRoot instances and produces a DiffResult.
    #
    # Uses LCS (longest common subsequence) alignment for paragraphs to
    # detect added, removed, and modified paragraphs. Optionally compares
    # formatting, structure, metadata, and styles.
    #
    # @example
    #   old_doc = DocumentFactory.from_file("v1.docx")
    #   new_doc = DocumentFactory.from_file("v2.docx")
    #   result = DocumentDiffer.new(old_doc, new_doc).diff
    #   puts result.summary
    class DocumentDiffer
      # Initialize with two documents and options.
      #
      # @param old_doc [Wordprocessingml::DocumentRoot] Original document
      # @param new_doc [Wordprocessingml::DocumentRoot] Modified document
      # @param options [Hash] Comparison options
      # @option options [Boolean] :text_only Skip formatting comparison
      # @option options [String] :part Focus on a specific part
      #   (styles/headers/content)
      def initialize(old_doc, new_doc, options: {})
        @old_doc = old_doc
        @new_doc = new_doc
        @options = options
      end

      # Perform the diff and return a DiffResult.
      #
      # @return [DiffResult]
      def diff
        DiffResult.new(
          text_changes: diff_text,
          format_changes: text_only? ? [] : diff_formatting,
          structure_changes: diff_structure,
          metadata_changes: diff_metadata,
          style_changes: diff_styles,
        )
      end

      # Paragraph-level formatting fields compared by reader name.
      PARA_FORMAT_FIELDS = { alignment: :alignment, style: :style }.freeze

      # Run-level formatting fields compared by reader name.
      RUN_FORMAT_FIELDS = {
        bold: :bold, italic: :italic, underline: :underline,
        font: :fonts, size: :size, color: :color
      }.freeze

      private

      # Whether to compare text only (skip formatting).
      #
      # @return [Boolean]
      def text_only?
        @options[:text_only] == true
      end

      # Compare paragraph text using LCS alignment.
      #
      # Aligns old and new paragraphs via LCS, then identifies added,
      # removed, and modified paragraphs.
      #
      # @return [Array<Hash>]
      def diff_text
        old_paras = @old_doc.paragraphs
        new_paras = @new_doc.paragraphs

        align_paragraphs(old_paras, new_paras).flat_map do |action, old_idx, new_idx|
          text_change(action, old_paras, new_paras, old_idx, new_idx)
        end.compact
      end

      # nil for kept pairs and modified pairs with identical text.
      def text_change(action, old_paras, new_paras, old_idx, new_idx)
        case action
        when :added
          build_change(:added, nil, new_paras[new_idx].text, position: new_idx)
        when :removed
          build_change(:removed, old_paras[old_idx].text, nil, position: old_idx)
        when :modified
          modified_text_change(old_paras[old_idx], new_paras[new_idx], new_idx)
        end
      end

      def modified_text_change(old_para, new_para, position)
        return nil if old_para.text == new_para.text

        build_change(:modified, old_para.text, new_para.text, position: position)
      end

      # Compare formatting of aligned paragraphs.
      #
      # Checks paragraph-level formatting (alignment, spacing, indentation,
      # numbering) and run-level formatting (bold, italic, underline, font,
      # size, color) for each aligned paragraph pair.
      #
      # @return [Array<Hash>]
      def diff_formatting
        old_paras = @old_doc.paragraphs
        new_paras = @new_doc.paragraphs

        align_paragraphs(old_paras, new_paras).flat_map do |action, old_idx, new_idx|
          next unless action == :modified

          pair = [old_paras[old_idx], new_paras[new_idx]]
          diff_paragraph_formatting(*pair, new_idx) + diff_run_formatting(*pair, new_idx)
        end.compact.flatten
      end

      # Compare document structure (paragraph/table counts, positions).
      #
      # @return [Array<Hash>]
      def diff_structure
        count_changes(:paragraph, @old_doc.paragraphs.size, @new_doc.paragraphs.size) +
          count_changes(:table, @old_doc.tables.size, @new_doc.tables.size)
      end

      def count_changes(kind, old_count, new_count)
        return [] if old_count == new_count

        [{
          type: :structure,
          change: :"#{kind}_count",
          old_count: old_count,
          new_count: new_count,
        }]
      end

      # Compare document metadata (core properties).
      #
      # @return [Hash]
      def diff_metadata
        old_cp = @old_doc.core_properties
        new_cp = @new_doc.core_properties

        fields = %i[title creator subject keywords
                    description last_modified_by revision
                    created modified]

        changes = {}
        fields.each do |field|
          old_val = metadata_value(old_cp, field)
          new_val = metadata_value(new_cp, field)
          changes[field] = { old: old_val, new: new_val } if old_val != new_val
        end

        changes
      end

      # Compare style definitions.
      #
      # Detects added, removed, and modified styles by comparing style
      # name and ID collections between the two documents.
      #
      # @return [Array<Hash>]
      def diff_styles
        old_styles = extract_styles(@old_doc)
        new_styles = extract_styles(@new_doc)

        added_style_changes(new_styles, old_styles) +
          removed_style_changes(old_styles, new_styles)
      end

      def added_style_changes(new_styles, old_styles)
        (new_styles.keys - old_styles.keys).map do |style_id|
          { type: :style, change: :added, style_id: style_id,
            name: new_styles[style_id] }
        end
      end

      def removed_style_changes(old_styles, new_styles)
        (old_styles.keys - new_styles.keys).map do |style_id|
          { type: :style, change: :removed, style_id: style_id,
            name: old_styles[style_id] }
        end
      end

      # Align old and new paragraphs using LCS on text content.
      #
      # Returns an array of tuples: [action, old_index, new_index]
      # where action is :kept, :added, :removed, or :modified.
      #
      # @param old_paras [Array<Paragraph>]
      # @param new_paras [Array<Paragraph>]
      # @return [Array<Array(Symbol, Integer, Integer)>]
      def align_paragraphs(old_paras, new_paras)
        Lcs.alignment(old_paras.map { |p| p.text.to_s },
                      new_paras.map { |p| p.text.to_s })
      end

      # Compare paragraph-level formatting between two paragraphs.
      #
      # @param old_para [Paragraph]
      # @param new_para [Paragraph]
      # @param position [Integer] Paragraph position in new document
      # @return [Array<Hash>]
      def diff_paragraph_formatting(old_para, new_para, position)
        PARA_FORMAT_FIELDS.filter_map do |field, method|
          old_val = format_value(old_para.properties, method)
          new_val = format_value(new_para.properties, method)
          next if old_val == new_val

          {
            type: :format, change: :modified, field: field.to_s,
            old: old_val, new: new_val, paragraph: position
          }
        end
      end

      # Compare run-level formatting between two paragraphs.
      #
      # Compares corresponding runs and reports formatting differences.
      #
      # @param old_para [Paragraph]
      # @param new_para [Paragraph]
      # @param position [Integer] Paragraph position in new document
      # @return [Array<Hash>]
      def diff_run_formatting(old_para, new_para, position)
        changes = []
        old_runs = old_para.runs
        new_runs = new_para.runs

        max_runs = [old_runs.size, new_runs.size].max
        max_runs.times do |i|
          changes.concat(run_format_changes(old_runs[i], new_runs[i], position, i))
        end

        changes
      end

      # nil on either side means the run was added or removed outright.
      def run_format_changes(old_run, new_run, position, run_idx)
        if old_run.nil?
          return [{ type: :format, change: :run_added,
                    paragraph: position, run_index: run_idx }]
        end
        if new_run.nil?
          return [{ type: :format, change: :run_removed,
                    paragraph: position, run_index: run_idx }]
        end

        compare_run_props(old_run.properties, new_run.properties,
                          position, run_idx)
      end

      # Compare two RunProperties instances.
      #
      # @param old_props [RunProperties, nil]
      # @param new_props [RunProperties, nil]
      # @param para_pos [Integer]
      # @param run_idx [Integer]
      # @return [Array<Hash>]
      def compare_run_props(old_props, new_props, para_pos, run_idx)
        RUN_FORMAT_FIELDS.filter_map do |field, method|
          old_val = run_prop_value(old_props, method)
          new_val = run_prop_value(new_props, method)
          next if old_val == new_val

          {
            type: :format, change: :modified, field: "run_#{field}",
            old: old_val, new: new_val, paragraph: para_pos, run: run_idx
          }
        end
      end

      # Extract a formatting value from paragraph properties.
      #
      # @param props [ParagraphProperties, nil]
      # @param method [Symbol]
      # @return [Object, nil]
      def format_value(props, method)
        return nil unless props

        val = case method
              when :alignment then props.alignment
              when :style then Array(props.style).first
              end
        unwrap_value(val)
      end

      # Extract a value from run properties.
      #
      # @param props [RunProperties, nil]
      # @param method [Symbol]
      # @return [Object, nil]
      def run_prop_value(props, method)
        return nil unless props

        raw = raw_run_prop(props, method)
        return nil if raw.nil?

        unwrap_value(raw)
      end

      def raw_run_prop(props, method)
        case method
        when :bold then props.bold
        when :italic then props.italic
        when :underline then props.underline
        else raw_run_prop_misc(props, method)
        end
      end

      def raw_run_prop_misc(props, method)
        case method
        when :fonts then props.fonts
        when :size then props.size
        when :color then props.color
        end
      end

      # Extract a metadata field value from core properties.
      #
      # @param props [CoreProperties, nil]
      # @param field [Symbol]
      # @return [String, nil]
      def metadata_value(props, field)
        return nil unless props

        raw = raw_metadata(props, field)
        return nil if raw.nil?

        unwrap_value(raw).to_s
      end

      def raw_metadata(props, field)
        case field
        when :title then props.title
        when :creator then props.creator
        when :subject then props.subject
        when :keywords then props.keywords
        when :description then props.description
        else raw_metadata_secondary(props, field)
        end
      end

      def raw_metadata_secondary(props, field)
        case field
        when :last_modified_by then props.last_modified_by
        when :revision then props.revision
        when :created then props.created
        when :modified then props.modified
        end
      end

      # Extract styles from a document as a hash of style_id => name.
      #
      # @param doc [Wordprocessingml::DocumentRoot]
      # @return [Hash{String => String}]
      def extract_styles(doc)
        styles = doc.styles_configuration&.styles
        return {} unless styles

        styles.filter_map do |style|
          style_id = style.styleId&.to_s
          next unless style_id

          [style_id, style_display_name(style.name)]
        end.to_h
      end

      # The style name may be a Serializable val wrapper or a plain value.
      def style_display_name(name_obj)
        if name_obj.is_a?(Lutaml::Model::Serializable) &&
            name_obj.class.attributes.key?(:val)
          name_obj.val
        else
          name_obj.to_s
        end
      end

      def unwrap_value(val)
        val.is_a?(Lutaml::Model::Serializable) && val.class.attributes.key?(:value) ? val.value : val
      end

      # Build a text change hash.
      #
      # @param change [Symbol] :added, :removed, or :modified
      # @param old_text [String, nil]
      # @param new_text [String, nil]
      # @param position [Integer]
      # @return [Hash]
      def build_change(change, old_text, new_text, position:)
        {
          type: :text,
          change: change,
          old: old_text,
          new: new_text,
          position: position,
        }
      end
    end
  end
end
