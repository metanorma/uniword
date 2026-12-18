# frozen_string_literal: true

module Uniword
  module Builder
    # Builds footnotes and endnotes for documents.
    #
    # Manages footnote/endnote creation, ID assignment, and wiring
    # references into the document body. Uses IdAllocator for all ID
    # assignment when available.
    class FootnoteBuilder
      def initialize(document, allocator: nil)
        @document = document
        @allocator = allocator
      end

      # Create a footnote and return a Run with a footnoteReference.
      #
      # @param text [String] Footnote text content
      # @yield [ParagraphBuilder] Builder for rich footnote content
      # @return [Wordprocessingml::Run] Run with footnote reference
      def footnote(text = nil, &block)
        id = next_footnote_id
        run = Wordprocessingml::Run.new(
          footnote_reference: Wordprocessingml::FootnoteReference.new(id: id.to_s),
        )
        create_footnote_entry(id, text, &block)
        run
      end

      # Create an endnote and return a Run with an endnoteReference.
      #
      # @param text [String] Endnote text content
      # @yield [ParagraphBuilder] Builder for rich endnote content
      # @return [Wordprocessingml::Run] Run with endnote reference
      def endnote(text = nil, &block)
        id = next_endnote_id
        run = Wordprocessingml::Run.new(
          endnote_reference: Wordprocessingml::EndnoteReference.new(id: id.to_s),
        )
        create_endnote_entry(id, text, &block)
        run
      end

      private

      def footnotes
        @document.model.footnotes ||= Wordprocessingml::Footnotes.new
      end

      def endnotes
        @document.model.endnotes ||= Wordprocessingml::Endnotes.new
      end

      def next_footnote_id
        if @allocator
          @allocator.alloc_footnote_id
        else
          @footnote_counter ||= 1
          id = @footnote_counter
          @footnote_counter += 1
          id
        end
      end

      def next_endnote_id
        if @allocator
          @allocator.alloc_endnote_id
        else
          @endnote_counter ||= 1
          id = @endnote_counter
          @endnote_counter += 1
          id
        end
      end

      def create_footnote_entry(id, text, &block)
        create_note_entry(Wordprocessingml::Footnote, footnotes.footnote_entries,
                          id, text, :footnote_ref,
                          Wordprocessingml::FootnoteRef, &block)
      end

      def create_endnote_entry(id, text, &block)
        create_note_entry(Wordprocessingml::Endnote, endnotes.endnote_entries,
                          id, text, :endnote_ref,
                          Wordprocessingml::EndnoteRef, &block)
      end

      def create_note_entry(note_class, entries, id, text, marker_attr,
                            marker_class, &block)
        # OOXML spec: regular footnotes must NOT have w:type.
        # Only separator/continuationSeparator use w:type.
        entry = note_class.new(id: id.to_s)
        para = build_note_paragraph(text, &block)
        prepend_ref_marker(para, marker_attr, marker_class)
        entry.paragraphs << para
        entries << entry
      end

      def build_note_paragraph(text)
        para = ParagraphBuilder.new(allocator: @allocator)
        if block_given?
          yield(para)
        elsif text
          para << text
        end
        para.build
      end

      # OOXML 17.11.10/17.11.11: a note body begins with the automatic
      # number marker (<w:footnoteRef/> / <w:endnoteRef/>); Word renders
      # the note's number from this marker. Without it the footnote pane
      # shows the body text with no number label.
      #
      # The marker run is prepended to BOTH the runs collection and
      # element_order: builder-built paragraphs carry an element_order
      # ("r" per appended run), and consumers that walk element_order —
      # the MHTML renderer's paragraph_content_to_html — would otherwise
      # render only the first "r" entry (the marker) and silently drop
      # the note body's runs.
      def prepend_ref_marker(paragraph, attr, marker_class)
        marker = Wordprocessingml::Run.new(attr => marker_class.new)
        paragraph.runs.unshift(marker)
        if paragraph.element_order.is_a?(Array)
          paragraph.element_order.unshift(
            Lutaml::Xml::Element.new("Element", "r"),
          )
        end
      end
    end
  end
end
