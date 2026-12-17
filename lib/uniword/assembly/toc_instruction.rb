# frozen_string_literal: true

require "lutaml/model"

module Uniword
  module Assembly
    # Table of Contents field instruction.
    #
    # Represents the TOC field code that Word uses to generate and update TOC.
    # Example field code: { TOC \o "1-3" \h \z \u }
    #
    # @example Create TOC instruction
    #   instr = TocInstruction.new(
    #     outline_levels: "1-3",
    #     hyperlinks: true,
    #     hidden_formats: true,
    #     use_paragraph_outline: true
    #   )
    class TocInstruction < Lutaml::Model::Serializable
      # @return [String, nil] Outline levels to include (e.g., "1-3")
      attribute :outline_levels, :string

      # @return [Boolean] Include hyperlinks in TOC
      attribute :hyperlinks, :boolean, default: -> { true }

      # @return [Boolean] Use hidden formats
      attribute :hidden_formats, :boolean, default: -> { true }

      # @return [Boolean] Use paragraph outline level
      attribute :use_paragraph_outline, :boolean, default: -> { true }

      # @return [Boolean] Preserve tab stops
      attribute :preserve_tabs, :boolean, default: -> { false }

      # @return [String, nil] Custom separator
      attribute :separator, :string

      # @return [String, nil] Custom leader
      attribute :leader, :string

      # Generate the field instruction string.
      #
      # @return [String] The TOC field instruction
      #
      # @example
      #   instr.to_s # => "TOC \\o \"1-3\" \\h \\z \\u"
      def to_s
        parts = ["TOC"]
        parts << outline_switch if outline_levels
        parts.concat(boolean_switches)
        parts << separator_switch if separator
        parts << leader_switch if leader
        parts.join(" ")
      end

      def outline_switch
        "\\o \"#{outline_levels}\""
      end

      def boolean_switches
        switches = []
        switches << '\\h' if hyperlinks
        switches << '\\z' if hidden_formats
        switches << '\\u' if use_paragraph_outline
        switches << '\\w' if preserve_tabs
        switches
      end

      def separator_switch
        "\\s \"#{separator}\""
      end

      def leader_switch
        "\\l \"#{leader}\""
      end

      # Parse a TOC field instruction string.
      #
      # @param str [String] The field instruction string
      # @return [TocInstruction] Parsed instruction
      #
      # @example
      #   TocInstruction.parse('TOC \\o "1-3" \\h \\z')
      def self.parse(str)
        return nil if str.nil? || str.strip.empty?

        instr = new
        instr.outline_levels = extract_quoted(str, /\\o\s+"([^"]+)"/)
        assign_switches(instr, str)
        instr.separator = extract_quoted(str, /\\s\s+"([^"]+)"/)
        instr.leader = extract_quoted(str, /\\l\s+"([^"]+)"/)
        instr
      end

      def self.assign_switches(instr, str)
        instr.hyperlinks = str.include?('\\h')
        instr.hidden_formats = str.include?('\\z')
        instr.use_paragraph_outline = str.include?('\\u')
        instr.preserve_tabs = str.include?('\\w')
      end

      def self.extract_quoted(str, pattern)
        match = str.match(pattern)
        match && match[1]
      end
    end
  end
end
