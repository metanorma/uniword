# frozen_string_literal: true

module Uniword
  module Diff
    module Semantic
      # LCS-based paragraph comparator. Aligns old and new paragraph
      # lists with a proper dynamic-programming LCS, classifies each
      # aligned pair, and emits changes for any pair that isn't
      # :unchanged.
      #
      # Reuses the paragraph text via `Paragraph#text`.
      module ParagraphComparator
        module_function

        # @param old_paras [Array<Wordprocessingml::Paragraph>]
        # @param new_paras [Array<Wordprocessingml::Paragraph>]
        # @yieldparam change [Change]
        # @return [void]
        def each_change(old_paras, new_paras, &block)
          old_paras ||= []
          new_paras ||= []
          old_keys = old_paras.map { |p| fingerprint(p) }
          new_keys = new_paras.map { |p| fingerprint(p) }
          alignment = align(old_keys, new_keys)

          emit_changes(alignment, old_paras, new_paras, &block)
        end

        # Stable text fingerprint for one paragraph. Identical text
        # produces identical fingerprints.
        #
        # @param paragraph [Wordprocessingml::Paragraph]
        # @return [String]
        def fingerprint(paragraph)
          (paragraph&.text || "").to_s
        end

        # DP LCS alignment of two arrays of fingerprints. Returns a
        # list of `[old_idx, new_idx]` pairs:
        #   - matching pair `[i, j]` when keys are equal
        #   - `[i, nil]` when old[i] is removed
        #   - `[nil, j]` when new[j] is added
        #
        # @param old_keys [Array<String>]
        # @param new_keys [Array<String>]
        # @return [Array<Array(Integer, Integer)>]
        def align(old_keys, new_keys)
          pairs = []
          cursor = [0, 0]
          lcs_match_pairs(old_keys, new_keys).each do |mi, mj|
            cursor = append_aligned_match(pairs, cursor, [mi, mj])
          end
          append_gaps(pairs, cursor, [old_keys.length, new_keys.length])
          pairs
        end

        def append_aligned_match(pairs, cursor, match)
          mi, mj = match
          i, j = cursor
          append_old_gap(pairs, i, mi)
          append_new_gap(pairs, j, mj)
          pairs << [mi, mj]
          [mi + 1, mj + 1]
        end

        def append_gaps(pairs, cursor, limits)
          i, j = cursor
          li, lj = limits
          append_old_gap(pairs, i, li)
          append_new_gap(pairs, j, lj)
        end

        def append_old_gap(pairs, from, to)
          (from...to).each { |k| pairs << [k, nil] }
        end

        def append_new_gap(pairs, from, to)
          (from...to).each { |k| pairs << [nil, k] }
        end

        # DP LCS: returns the list of matching (i, j) pairs in order.
        #
        # @param a [Array<String>]
        # @param b [Array<String>]
        # @return [Array<Array(Integer, Integer)>]
        def lcs_match_pairs(left, right)
          table = build_lcs_table(left, right)
          backtrack(table, left, right, left.length, right.length)
        end

        def build_lcs_table(left, right)
          n = left.length
          m = right.length
          table = Array.new(n + 1) { Array.new(m + 1, 0) }
          (1..n).each do |row|
            (1..m).each do |col|
              table[row][col] = lcs_cell(table, left, right, row, col)
            end
          end
          table
        end

        def lcs_cell(table, left, right, row, col)
          if lcs_keys_match?(left, right, row, col)
            table[row - 1][col - 1] + 1
          else
            [table[row - 1][col], table[row][col - 1]].max
          end
        end

        def lcs_keys_match?(left, right, row, col)
          left[row - 1] == right[col - 1]
        end

        # Backtrack through the DP table to recover matching pairs.
        def backtrack(table, left, right, row, col)
          matches = []
          while row.positive? && col.positive?
            row, col, match = backtrack_step(table, left, right, row, col)
            matches.unshift(match) if match
          end
          matches
        end

        def backtrack_step(table, left, right, row, col)
          if lcs_keys_match?(left, right, row, col)
            [row - 1, col - 1, [row - 1, col - 1]]
          elsif table[row - 1][col] >= table[row][col - 1]
            [row - 1, col, nil]
          else
            [row, col - 1, nil]
          end
        end

        def emit_changes(alignment, old_paras, new_paras)
          collapse_remove_add_pairs(alignment).each do |old_idx, new_idx|
            change = change_for(old_idx, new_idx, old_paras, new_paras)
            yield change if change
          end
        end

        def change_for(old_idx, new_idx, old_paras, new_paras)
          if old_idx.nil?
            Change.new(kind: :added, new_index: new_idx,
                       description: "Paragraph #{new_idx + 1} added")
          elsif new_idx.nil?
            Change.new(kind: :removed, old_index: old_idx,
                       description: "Paragraph #{old_idx + 1} removed")
          elsif !identical?(old_paras[old_idx], new_paras[new_idx])
            classify_modified(old_paras[old_idx], new_paras[new_idx], old_idx, new_idx)
          end
        end

        # Collapse adjacent `[i, nil], [nil, j]` pairs into `[i, j]`
        # modified pairs. Without this, text edits show as one remove
        # + one add instead of one modification.
        #
        # @param alignment [Array<Array(Integer, Integer)>]
        # @return [Array<Array(Integer, Integer)>]
        def collapse_remove_add_pairs(alignment)
          result = []
          index = 0
          while index < alignment.length
            pair, step = collapsed_pair(alignment, index)
            result << pair
            index += step
          end
          result
        end

        def collapsed_pair(alignment, index)
          curr = alignment[index]
          nxt = alignment[index + 1]
          if remove_add_pair?(curr, nxt)
            [[curr[0], nxt[1]], 2]
          else
            [curr, 1]
          end
        end

        def remove_add_pair?(curr, nxt)
          curr[0] && curr[1].nil? && nxt && nxt[0].nil? && nxt[1]
        end

        # Two paragraphs are identical when their full XML is byte-
        # equal — same text AND same formatting AND same structure.
        def identical?(old_para, new_para)
          old_para.to_xml == new_para.to_xml
        end

        # Classify a modified pair by what changed.
        def classify_modified(old_para, new_para, old_idx, new_idx)
          modifier = modifier_for(old_para, new_para)
          Change.new(
            kind: :modified,
            modifier: modifier,
            old_index: old_idx,
            new_index: new_idx,
            description: "Paragraph #{old_idx + 1} -> #{new_idx + 1} " \
                         "(#{modifier})",
          )
        end

        # Decide what changed between two paragraphs with the same
        # text but different XML.
        def modifier_for(old_para, new_para)
          return :text if old_para.text != new_para.text

          old_xml = old_para.to_xml
          new_xml = new_para.to_xml
          return :format if format_only_change?(old_xml, new_xml)

          :structure
        end

        # Heuristic: a format-only change alters rPr but not run
        # structure. True when removing all `<w:rPr>...</w:rPr>`
        # blocks equalizes the XML.
        def format_only_change?(old_xml, new_xml)
          stripped_old = old_xml.gsub(%r{<w:rPr>.*?</w:rPr>}m, "")
          stripped_new = new_xml.gsub(%r{<w:rPr>.*?</w:rPr>}m, "")
          stripped_old == stripped_new
        end
      end
    end
  end
end
