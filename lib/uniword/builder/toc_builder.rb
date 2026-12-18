# frozen_string_literal: true

module Uniword
  module Builder
    # Builds Table of Contents for documents.
    #
    # @example Add a TOC to a document
    #   doc.paragraph do |p|
    #     p << Builder.toc('Table of Contents')
    #   end
    class TocBuilder
      # Create a TOC as structured content (paragraphs with field codes)
      #
      # @param title [String] TOC title
      # @param styles [Array<String>] Heading styles to include
      # @return [Array<Wordprocessingml::Paragraph>] TOC paragraphs
      def self.build(title: "Table of Contents", styles: nil)
        _ = styles # accepted for API compatibility
        [title_paragraph(title), toc_paragraph]
      end

      def self.title_paragraph(title)
        para = Wordprocessingml::Paragraph.new
        para.runs << Wordprocessingml::Run.new(text: title)
        para
      end

      def self.toc_paragraph
        para = Wordprocessingml::Paragraph.new
        para.field_chars << field_char("begin")
        para.instr_text << instruction_text
        para.field_chars << field_char("separate")
        para.field_chars << field_char("end")
        para
      end

      def self.field_char(type)
        Wordprocessingml::FieldChar.new(fldCharType: type)
      end

      def self.instruction_text
        instr = Wordprocessingml::InstrText.new
        instr.text = ' TOC \\o "1-3" \\h \\z \\u '
        instr
      end
      private_class_method :title_paragraph, :toc_paragraph, :field_char,
                           :instruction_text
    end
  end
end
