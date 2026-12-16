# frozen_string_literal: true

module Uniword
  module Builder
    # Shared run utilities used by both ParagraphBuilder (build-time) and
    # Reconciler::Helpers (reconcile-time).
    #
    # Provides canonical implementations of run classification and merging.
    # Both modules delegate here to ensure identical behavior.
    module RunUtils
      module_function

      # Structural elements that make a run non-empty and non-text-only.
      STRUCTURAL_ELEMENTS = %i[
        drawings pictures alternate_content footnote_reference
        endnote_reference footnote_ref endnote_ref comment_reference
        field_char instr_text sym tab position_tab no_break_hyphen del_text
      ].freeze

      # Additional structural elements that make a run non-empty.
      EMPTY_RUN_EXTRA_ELEMENTS = %i[
        last_rendered_page_break separator_char continuation_separator_char
      ].freeze

      # Whether a run contains no renderable content.
      #
      # A run is empty only if it has no text content and no structural
      # elements (breaks, tabs, drawings, field chars, etc.).
      def empty_run?(run)
        return false if Array(run.break).any?
        return false if elements_present?(run, STRUCTURAL_ELEMENTS)
        return false if elements_present?(run, EMPTY_RUN_EXTRA_ELEMENTS)

        run.text_string.empty?
      end

      # Whether a run contains only text (no structural elements).
      #
      # Runs with drawings, breaks, tabs, field chars, etc. are NOT
      # text-only and should never be merged with other runs.
      def text_only_run?(run)
        return false if elements_present?(run, STRUCTURAL_ELEMENTS)
        return false if Array(run.break).any?

        true
      end

      def elements_present?(run, names)
        names.any? { |name| Array(run.method(name).call).any? }
      end

      # Whether two runs have identical formatting (RunProperties).
      def properties_match?(first, second)
        rpr_first = first.properties
        rpr_second = second.properties
        return true if rpr_first.nil? && rpr_second.nil?
        return false if rpr_first.nil? || rpr_second.nil?

        rpr_first.to_xml == rpr_second.to_xml
      end

      # Whether two text-only runs can be merged.
      #
      # Runs can be merged if both are text-only with identical formatting.
      def mergeable?(existing, incoming)
        return false unless text_only_run?(existing) && text_only_run?(incoming)
        return false if incoming.text_string.empty?

        properties_match?(existing, incoming)
      end

      # Merge source run's text into target run.
      #
      # Handles xml:space="preserve" for whitespace-sensitive content.
      def merge_text(target, source)
        if Array(source.text).any?
          existing = target.text_string
          appended = source.text_string
          combined = existing + appended
          new_text = Wordprocessingml::Text.new(content: combined)
          if Wordprocessingml::Text.preserve_whitespace?(combined)
            new_text.xml_space = "preserve"
          end
          target.text = new_text
        end
      end
    end
  end
end
