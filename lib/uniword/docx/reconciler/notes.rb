# frozen_string_literal: true

module Uniword
  module Docx
    class Reconciler
      # Footnote and endnote reconciliation.
      #
      # Ensures notes are structurally valid with separators, proper ordering
      # and sequential IDs. Creates missing notes/settings pairs and strips
      # invalid types.
      module Notes
        def reconcile_note_references
          %i[footnote endnote].each do |type|
            reconcile_note_reference_type(type)
          end
        end

        def reconcile_note_reference_type(type)
          ref_ids = collect_note_ids(type)
          return if ref_ids.empty?

          current = ensure_notes_collection(type)
          defined_set = note_entries_for(current, type).map(&:id).to_set

          missing = ref_ids.reject { |id| defined_set.include?(id) }
          return if missing.empty?

          create_missing_note_entries(current, type, missing)
        end

        # The notes part for `type`, created when the document
        # references notes but the part is absent.
        def ensure_notes_collection(type)
          current = notes_collection_for(type)
          return current if current

          ensure_notes_part(type)
          notes_collection_for(type)
        end

        def create_missing_note_entries(current, type, missing)
          entries = note_entries_for(current, type)
          missing.each { |id| entries << placeholder_note_entry(entry_class(type), id) }
          record_fix(FixCodes::NOTE_DEFINITION_CREATED,
                     "Created missing #{type}note definitions for ids=#{missing.join(', ')}",
                     part: notes_part_for(type))
        end

        def placeholder_note_entry(klass, id)
          klass.new(
            id: id,
            paragraphs: [Wordprocessingml::Paragraph.new(
              runs: [Wordprocessingml::Run.new(
                text: Wordprocessingml::Text.new(content: " "),
              )],
            )],
          )
        end

        def reconcile_footnotes
          reconcile_notes_type(
            notes: package.footnotes,
            notes_setter: ->(v) { package.footnotes = v },
            has_pr: package.settings&.footnote_pr,
            type: :footnote,
            create_message: "Created footnotes.xml to match footnotePr in settings",
            pr_message: "Added footnotePr to settings to match footnotes.xml",
          )
        end

        def reconcile_endnotes
          reconcile_notes_type(
            notes: package.endnotes,
            notes_setter: ->(v) { package.endnotes = v },
            has_pr: package.settings&.endnote_pr,
            type: :endnote,
            create_message: "Created endnotes.xml to match endnotePr in settings",
            pr_message: "Added endnotePr to settings to match endnotes.xml",
          )
        end

        private

        def reconcile_notes_type(notes:, notes_setter:, has_pr:, type:,
                                 create_message:, pr_message:)
          ensure_notes_pair(notes, notes_setter, has_pr, type,
                            create_message: create_message,
                            pr_message: pr_message)
          current = notes_collection_for(type)
          return unless current

          finalize_notes(current, note_entries_for(current, type), type)
        end

        # A notes part and its settings footnotePr/endnotePr travel in
        # pairs: create whichever of the two is missing.
        def ensure_notes_pair(notes, notes_setter, has_pr, type,
                              create_message:, pr_message:)
          if has_pr && !notes
            notes_setter.call(minimal_notes(type))
            record_fix(FixCodes::NOTE_PAIR_CREATED, create_message,
                       part: notes_part_for(type))
          elsif notes && !has_pr
            package.settings ||= Wordprocessingml::Settings.new
            assign_note_pr(package.settings, type)
            record_fix(FixCodes::NOTE_PAIR_CREATED, pr_message,
                       part: "word/settings.xml")
          end
        end

        def finalize_notes(notes, entries, type)
          ensure_separators(notes, type, entries)
          strip_invalid_note_types(entries, type)
          deduplicate_note_ids(entries, type)
          strip_empty_runs_from_notes(entries)
          reorder_notes_by_reference(entries, type)
          backfill_and_renumber_notes(entries, type) unless builder_managed?
          set_mc_ignorable(notes, prefixes: FULL_IGNORABLE)
        end

        def backfill_and_renumber_notes(entries, type)
          backfill_note_paragraphs(entries, type)
          renumber_notes(entries, type)
        end

        # fn:N / en:N seeds keep generated IDs stable per note kind.
        def backfill_note_paragraphs(entries, type)
          prefix = type == :footnote ? "fn" : "en"

          entries.each_with_index do |entry, eidx|
            backfill_paragraphs(entry.paragraphs, generate_rsid,
                                "#{prefix}:#{eidx}")
          end
        end

        def minimal_notes(type)
          entries = [separator_entry(type), continuation_entry(type)]
          build_notes_collection(type, entries: entries)
        end

        def entry_class(type)
          type == :footnote ? Wordprocessingml::Footnote : Wordprocessingml::Endnote
        end

        def separator_entry(type)
          entry_class(type).new(
            id: "-1", type: "separator",
            paragraphs: [separator_paragraph(:separator)]
          )
        end

        def continuation_entry(type)
          entry_class(type).new(
            id: "0", type: "continuationSeparator",
            paragraphs: [separator_paragraph(:continuation)]
          )
        end

        def separator_paragraph(kind = :separator)
          sep_attr = kind == :separator ? :separator_char : :continuation_separator_char
          sep_class = kind == :separator ? Wordprocessingml::SeparatorChar : Wordprocessingml::ContinuationSeparatorChar
          sep_run = Wordprocessingml::Run.new(sep_attr => sep_class.new)
          Wordprocessingml::Paragraph.new(
            properties: Wordprocessingml::ParagraphProperties.new(
              spacing: Properties::Spacing.new(after: 0, line: 240,
                                               line_rule: "auto"),
            ),
            runs: [sep_run],
          )
        end

        def ensure_separators(_notes, type, entries)
          repair_separator_entries(entries)
          prepend_missing_structural_entries(entries, type)
        end

        def repair_separator_entries(entries)
          entries.each do |entry|
            next unless %w[separator continuationSeparator].include?(entry.type)
            next if entry.paragraphs.empty?

            entry.paragraphs.each do |p|
              strip_empty_runs(p)
              ensure_separator_run(p, entry.type)
            end
          end
        end

        def prepend_missing_structural_entries(entries, type)
          ids = entries.to_set(&:id)
          entries.unshift(separator_entry(type)) unless ids.include?("-1")
          entries.unshift(continuation_entry(type)) unless ids.include?("0")
        end

        def ensure_separator_run(para, type)
          has_sep = para.runs.any? do |r|
            r.separator_char || r.continuation_separator_char
          end
          return if has_sep

          sep = if type == "separator"
                  Wordprocessingml::Run.new(separator_char: Wordprocessingml::SeparatorChar.new)
                else
                  Wordprocessingml::Run.new(continuation_separator_char: Wordprocessingml::ContinuationSeparatorChar.new)
                end
          para.runs << sep
        end

        def strip_invalid_note_types(entries, type)
          stripped = invalid_typed_ids(entries)
          return if stripped.empty?

          record_fix(FixCodes::NOTE_INVALID_TYPE_STRIPPED,
                     "Stripped invalid w:type from #{type}note ids=#{stripped.join(', ')}",
                     part: notes_part_for(type))
        end

        def invalid_typed_ids(entries)
          entries.each_with_object([]) do |entry, ids|
            next if VALID_NOTE_TYPES.include?(entry.type)
            next unless entry.type

            ids << entry.id
            entry.type = nil
          end
        end

        def deduplicate_note_ids(entries, type)
          dup_ids = duplicate_note_ids(entries)
          return if dup_ids.empty?

          record_fix(FixCodes::NOTE_DUPLICATE_ID_REMOVED,
                     "Removed duplicate #{type}note ids=#{dup_ids.join(', ')}",
                     part: notes_part_for(type))
        end

        # Removes later duplicates in place; returns their ids in order.
        def duplicate_note_ids(entries)
          seen = {}
          dup_ids = []
          entries.reject! do |entry|
            duplicate = seen[entry.id]
            track_duplicate(dup_ids, seen, entry.id, duplicate)
            duplicate
          end
          dup_ids
        end

        def track_duplicate(dup_ids, seen, id, duplicate)
          if duplicate
            dup_ids << id
          else
            seen[id] = true
          end
        end

        def reorder_notes_by_reference(entries, type)
          body = package.document&.body
          return unless body

          ref_order = collect_note_reference_order(body, type)
          return if ref_order.empty?
          return if user_entries(entries).size <= 1

          reordered = ordered_user_entries(entries, ref_order)
          return unless reordered

          rewrite_notes_entries(entries, reordered, type)
        end

        # User entries ordered by first reference, unreferenced ones
        # appended; nil when already in that order.
        def ordered_user_entries(entries, ref_order)
          user = user_entries(entries)
          by_id = user.group_by(&:id)

          reordered = ref_order.filter_map { |id| by_id[id]&.first }
          reordered.concat(user.reject { |e| ref_order.to_set.include?(e.id) })
          reordered == user ? nil : reordered
        end

        def rewrite_notes_entries(entries, reordered, type)
          structural = entries.select { |e| VALID_NOTE_TYPES.include?(e.type) }

          entries.clear
          structural.each { |e| entries << e }
          reordered.each { |e| entries << e }

          record_fix(FixCodes::NOTE_PAIR_CREATED,
                     "Reordered #{type}notes by first reference in document body",
                     part: notes_part_for(type))
        end

        def user_entries(entries)
          entries.reject { |e| VALID_NOTE_TYPES.include?(e.type) }
        end

        def renumber_notes(entries, type)
          user = user_entries(entries)
          return if user.size <= 1

          id_map = sequential_id_map(user)
          return if id_map.empty?
          return unless repoint_note_references?(type, id_map)

          record_fix(FixCodes::NOTE_PAIR_CREATED,
                     "Renumbered #{type}note IDs sequentially (#{id_map.size} changed)",
                     part: notes_part_for(type))
        end

        # Old id → new sequential id for entries whose number changed.
        def sequential_id_map(user)
          id_map = {}
          user.each_with_index do |entry, idx|
            new_id = (idx + 1).to_s
            next if entry.id == new_id

            id_map[entry.id] = new_id
            entry.id = new_id
          end
          id_map
        end

        # Returns false when there is no document body to repoint.
        def repoint_note_references?(type, id_map)
          body = package.document&.body
          return false unless body

          walk_body_paragraphs(body) do |para|
            repoint_paragraph_note_refs(para, type, id_map)
          end
          true
        end

        def repoint_paragraph_note_refs(para, type, id_map)
          para.runs.each do |run|
            ref = note_reference_from_run(run, type)
            next unless ref && ref.id && id_map.key?(ref.id)

            ref.id = id_map[ref.id]
          end
        end

        def collect_note_reference_order(body, type)
          seen = []

          walk_body_paragraphs(body) do |para|
            para.runs.each do |run|
              ref = note_reference_from_run(run, type)
              next unless ref && ref.id

              seen << ref.id unless seen.include?(ref.id)
            end
          end

          seen
        end

        # note_reference_from_run lives in Helpers (single source for note-type dispatch).

        def collect_note_ids(type)
          ids = []
          body = package.document&.body
          return ids unless body

          walk_body_paragraphs(body) do |para|
            para.runs.each do |run|
              ref = note_reference_from_run(run, type)
              ids << ref.id if ref&.id
            end
          end
          ids
        end

        def ensure_notes_part(type)
          notes = build_notes_collection(
            type,
            entries: [separator_entry(type), continuation_entry(type)],
          )
          set_notes_collection(notes, type)
        end
      end
    end
  end
end
