# frozen_string_literal: true

module Uniword
  module Diff
    # Produces a tracked-changes (redline) document from two revisions.
    #
    # The base document (the old revision) is rewritten in place: a
    # paragraph removed in the new revision has its runs wrapped in
    # w:del and its paragraph mark marked deleted; an added paragraph
    # is inserted with its runs wrapped in w:ins and its paragraph
    # mark marked inserted; a modified paragraph keeps the base text
    # with the word-level delta emitted as interleaved w:del / w:ins
    # runs. Tables pass through unchanged (issue #77 scope item 3).
    #
    # Revision identity (w:id, author, date) is deterministic per
    # change position, so the same pair of documents always produces
    # the same redline.
    #
    # @example
    #   base = DocumentFactory.from_file("old.docx")
    #   revised = DocumentFactory.from_file("new.docx")
    #   result = Redliner.new(base, revised, author: "Alice").redline
    #   result.document.save("redline.docx")
    class Redliner
      include Builder::DeterministicId

      DEFAULT_AUTHOR = "uniword"

      # Tokenizer: words and whitespace runs, originals preserved so
      # concatenation reproduces the paragraph text exactly.
      TOKEN_PATTERN = /\S+|\s+/

      # Wordprocessingml::Paragraph children the redliner does not
      # rebuild; their element_order entries are carried over on
      # rewritten paragraphs.
      REBUILT_CHILDREN = %w[pPr r ins del].freeze

      SEGMENT_NAMES = { keep: "r", del: "del", ins: "ins" }.freeze

      # @param old_doc [Wordprocessingml::DocumentRoot] base revision,
      #   rewritten in place into the redline
      # @param new_doc [Wordprocessingml::DocumentRoot] revised version
      # @param author [String] revision author for emitted changes
      # @param date [String, nil] revision date (ISO 8601) for emitted
      #   changes; omitted from the XML when nil
      def initialize(old_doc, new_doc, author: DEFAULT_AUTHOR, date: nil)
        @old_doc = old_doc
        @new_doc = new_doc
        @author = author
        @date = date
        @inserted = 0
        @old_cursor = 0
        @seq = 0
        @stats = Hash.new(0)
      end

      # Rewrite the base document into a redline.
      #
      # @return [RedlineResult] the redlined document plus change stats
      def redline
        Lcs.alignment(old_texts, new_texts).each { |step| apply(step) }
        RedlineResult.new(document: @old_doc, stats: @stats)
      end

      private

      def body
        @old_doc.body
      end

      def old_paras
        body.paragraphs
      end

      def new_paras
        @new_doc.body&.paragraphs || []
      end

      def old_texts
        old_paras.map { |p| p.text.to_s }
      end

      def new_texts
        new_paras.map { |p| p.text.to_s }
      end

      def apply((action, old_i, new_i))
        case action
        when :kept then apply_kept
        when :modified then apply_modified(old_i, new_i)
        when :removed then apply_removed(old_i)
        when :added then apply_added(new_i)
        end
      end

      def apply_kept
        @stats[:kept] += 1
        @old_cursor += 1
      end

      def apply_modified(old_i, new_i)
        if old_paras[old_i].text == new_paras[new_i].text
          @stats[:kept] += 1
        else
          rewrite_modified(old_paras[old_i], new_paras[new_i])
          @stats[:modified] += 1
        end
        @old_cursor += 1
      end

      def apply_removed(old_i)
        mark_deleted(old_paras[old_i])
        @stats[:removed] += 1
        @old_cursor += 1
      end

      def apply_added(new_i)
        insert_added(new_paras[new_i])
        @stats[:added] += 1
      end

      # Word-level delta of two paragraphs as ordered segments.
      #
      # Contiguous tokens from the same source run merge into one
      # segment, so a single-span change yields exactly one revision
      # element, the way Word writes redlines.
      #
      # @return [Array<Hash>] { kind: :keep/:del/:ins, text:, properties: }
      def diff_segments(old_para, new_para)
        old_tokens = tokenize(old_para)
        new_tokens = tokenize(new_para)
        segments, current = collect_segments(old_tokens, new_tokens)
        merge(segments, current, nil, nil, nil)
        segments.reject { |segment| segment[:text].empty? }
      end

      def collect_segments(old_tokens, new_tokens)
        segments = []
        current = nil
        Lcs.alignment(old_tokens.map(&:last), new_tokens.map(&:last))
          .each do |action, old_i, new_i|
          current = merge_alignment_step(segments, current, action,
                                         old_i && old_tokens[old_i],
                                         new_i && new_tokens[new_i])
        end
        [segments, current]
      end

      def merge_alignment_step(segments, current, action, old_token, new_token)
        if %i[kept removed modified].include?(action)
          kind = action == :kept ? :keep : :del
          current = merge(segments, current, kind, old_token.last,
                          old_token.first.properties)
        end
        return current unless %i[added modified].include?(action)

        merge(segments, current, :ins, new_token.last,
              new_token.first.properties)
      end

      # Append a token to the current segment, or start a new one when
      # the kind or the owning run's properties change.
      def merge(segments, current, kind, text, properties)
        if current && current[:kind] == kind &&
            current[:properties].equal?(properties)
          current[:text] << text
          return current
        end

        segments << current if current
        segment = { kind: kind, text: +"", properties: properties }
        segment[:text] << text if text
        segment
      end

      # Tokens of a paragraph as [run, text] pairs.
      def tokenize(para)
        para.runs.flat_map do |run|
          run.text_string.to_s.scan(TOKEN_PATTERN).map { |t| [run, t] }
        end
      end

      def rewrite_modified(old_para, new_para)
        state = initial_rewrite_state(old_para)
        diff_segments(old_para, new_para).each do |segment|
          apply_segment(state, segment)
        end
        old_para.runs = state[:kept_runs]
        old_para.deletions = state[:deletions]
        old_para.insertions = state[:insertions]
        set_paragraph_order(old_para, state[:names])
      end

      def initial_rewrite_state(old_para)
        { kept_runs: [], deletions: [], insertions: [],
          names: old_para.properties ? ["pPr"] : [] }
      end

      def apply_segment(state, segment)
        kind = segment[:kind]
        case kind
        when :keep then state[:kept_runs] << kept_run(segment)
        when :del then state[:deletions] << deletion(segment)
        when :ins then state[:insertions] << insertion(segment)
        end
        state[:names] << SEGMENT_NAMES[kind]
      end

      def kept_run(segment)
        Wordprocessingml::Run.new(
          properties: segment[:properties], text: segment[:text],
        )
      end

      def deletion(segment)
        Wordprocessingml::Deletion.new(
          id: next_id, author: @author, date: @date,
          runs: [Wordprocessingml::Run.new(
            properties: segment[:properties],
            del_text: deleted_text(segment[:text]),
          )]
        )
      end

      def insertion(segment)
        Wordprocessingml::Insertion.new(
          id: next_id, author: @author, date: @date,
          runs: [Wordprocessingml::Run.new(
            properties: segment[:properties], text: segment[:text],
          )]
        )
      end

      # Wrap every run of a removed paragraph in w:del and mark the
      # paragraph mark deleted, so accepting the revision drops the
      # whole paragraph.
      def mark_deleted(para)
        deleted_runs = para.runs.map { |run| deleted_run(run) }
        para.runs = []

        names = para.properties ? ["pPr"] : []
        names += assign_deleted_runs(para, deleted_runs)
        mark_deleted_paragraph_mark(para)
        set_paragraph_order(para, names)
      end

      def assign_deleted_runs(para, deleted_runs)
        return [] if deleted_runs.empty?

        para.deletions = [Wordprocessingml::Deletion.new(
          id: next_id, author: @author, date: @date, runs: deleted_runs,
        )]
        ["del"]
      end

      def mark_deleted_paragraph_mark(para)
        props = ensure_mark(para)
        props.run_properties ||= Wordprocessingml::RunProperties.new
        props.run_properties.del =
          Wordprocessingml::DeletedParagraphMark.new(
            id: next_id, author: @author, date: @date,
          )
      end

      def deleted_text(text)
        deleted = Wordprocessingml::DeletedText.new(content: text)
        if Wordprocessingml::Text.preserve_whitespace?(text)
          deleted.xml_space = "preserve"
        end
        deleted
      end

      def deleted_run(run)
        text = run.text_string.to_s
        return run if text.empty?

        Wordprocessingml::Run.new(properties: run.properties,
                                  del_text: deleted_text(text))
      end

      # Insert a new-only paragraph with its runs wrapped in w:ins and
      # its paragraph mark marked inserted, right before the base
      # paragraph the alignment cursor sits on.
      def insert_added(new_para)
        para = build_added_paragraph(new_para)
        names = ["pPr"] + assign_added_runs(para, new_para)
        set_paragraph_order(para, names)
        position = @old_cursor + @inserted
        body.paragraphs.insert(position, para)
        insert_order_entry(position)
        @inserted += 1
      end

      def build_added_paragraph(new_para)
        para = Wordprocessingml::Paragraph.new
        para.properties = new_para.properties || Wordprocessingml::ParagraphProperties.new
        para.properties.run_properties ||= Wordprocessingml::RunProperties.new
        para.properties.run_properties.ins =
          Wordprocessingml::InsertedParagraphMark.new(
            id: next_id, author: @author, date: @date,
          )
        para
      end

      def assign_added_runs(para, new_para)
        return [] unless new_para.runs.any?

        para.insertions = [Wordprocessingml::Insertion.new(
          id: next_id, author: @author, date: @date,
          runs: new_para.runs.dup
        )]
        ["ins"]
      end

      # Record the paragraph's child sequence in element_order so the
      # interleaved runs / del / ins serialize in emission order and
      # untouched children (hyperlinks, bookmarks, comments) survive.
      def set_paragraph_order(para, names)
        carried = carried_children(para)
        para.element_order = (names + carried).map do |name|
          Lutaml::Xml::Element.new("Element", name)
        end
      end

      def carried_children(para)
        order = para.element_order
        return [] if order.nil? || order.empty?

        order.map(&:name).reject { |name| REBUILT_CHILDREN.include?(name) }
      end

      # Insert the element_order entry for a body paragraph added at
      # +paragraph_index+ so it serializes at its document position.
      def insert_order_entry(paragraph_index)
        order = body.element_order
        return if order.nil? || order.empty?

        order = Ooxml::ElementOrder.mutable_order(body)
        at = insertion_index(order, paragraph_index)
        order.insert(at, Lutaml::Xml::Element.new("Element", "p"))
      end

      def insertion_index(order, paragraph_index)
        p_positions = order.each_index.select { |i| order[i].name == "p" }
        return p_positions[paragraph_index] if paragraph_index < p_positions.size

        order.index { |e| e.name == "sectPr" } || order.size
      end

      def ensure_mark(para)
        para.properties ||= Wordprocessingml::ParagraphProperties.new
        para.properties
      end

      def next_id
        @seq += 1
        deterministic_id("uniword-redline", @seq).to_s
      end
    end
  end
end
