# frozen_string_literal: true

module Uniword
  module Diff
    # Longest-common-subsequence alignment over sequences.
    #
    # Shared substrate for the differ (paragraph alignment) and the
    # redliner (paragraph and word-token alignment). Sequences are
    # compared by element equality, so both operate on plain strings.
    module Lcs
      # Matched (old_index, new_index) pairs, ascending.
      #
      # @param old_seq [Array] base sequence
      # @param new_seq [Array] revised sequence
      # @return [Array<Array(Integer, Integer)>]
      def self.pairs(old_seq, new_seq)
        dp = lcs_table(old_seq, new_seq)
        backtrack_matches(old_seq, new_seq, dp)
      end

      def self.lcs_table(old_seq, new_seq)
        m = old_seq.size
        n = new_seq.size
        dp = Array.new(m + 1) { Array.new(n + 1, 0) }
        (1..m).each do |i|
          (1..n).each do |j|
            dp[i][j] = lcs_cell(old_seq, new_seq, dp, i, j)
          end
        end
        dp
      end

      def self.lcs_cell(old_seq, new_seq, matrix, row, col)
        if same_element?(old_seq, new_seq, row, col)
          diagonal(matrix, row, col) + 1
        else
          [matrix[row - 1][col], matrix[row][col - 1]].max
        end
      end

      def self.same_element?(old_seq, new_seq, row, col)
        old_seq[row - 1] == new_seq[col - 1]
      end

      def self.diagonal(matrix, row, col)
        matrix[row - 1][col - 1]
      end

      def self.backtrack_matches(old_seq, new_seq, matrix)
        matches = []
        i = old_seq.size
        j = new_seq.size
        while i.positive? && j.positive?
          i, j, match = backtrack_step(old_seq, new_seq, matrix, i, j)
          matches << match if match
        end
        matches.reverse
      end

      def self.backtrack_step(old_seq, new_seq, matrix, row, col)
        if same_element?(old_seq, new_seq, row, col)
          [row - 1, col - 1, [row - 1, col - 1]]
        elsif diagonal_greater_or_equal?(matrix, row, col)
          [row - 1, col, nil]
        else
          [row, col - 1, nil]
        end
      end

      def self.diagonal_greater_or_equal?(matrix, row, col)
        matrix[row - 1][col] >= matrix[row][col - 1]
      end

      # Alignment walk over two sequences.
      #
      # Returns tuples [action, old_index, new_index] in document
      # order, where action is :kept or :modified (both indexes set),
      # :removed (old only), or :added (new only).
      #
      # @param old_seq [Array]
      # @param new_seq [Array]
      # @return [Array<Array(Symbol, Integer, Integer)>]
      def self.alignment(old_seq, new_seq)
        lcs = pairs(old_seq, new_seq)
        state = [0, 0, 0]
        result = []
        while state[0] < old_seq.size || state[1] < new_seq.size
          result << alignment_step(old_seq, new_seq, lcs, state)
        end
        result
      end

      def self.alignment_step(old_seq, new_seq, lcs, state)
        old_in_lcs, new_in_lcs = lcs_flags(lcs, state)
        if old_in_lcs && new_in_lcs
          step_matched(old_seq, new_seq, state)
        elsif old_in_lcs
          step_add(state)
        elsif new_in_lcs
          step_remove(state)
        else
          step_unmatched(old_seq, new_seq, state)
        end
      end

      def self.lcs_flags(lcs, state)
        old_i, new_i, lcs_idx = state
        [in_lcs?(lcs, lcs_idx, 0, old_i), in_lcs?(lcs, lcs_idx, 1, new_i)]
      end

      def self.in_lcs?(lcs, lcs_idx, pair_index, value)
        lcs_idx < lcs.size && lcs[lcs_idx][pair_index] == value
      end

      def self.step_matched(old_seq, new_seq, state)
        old_i, new_i, lcs_idx = state
        action = old_seq[old_i] == new_seq[new_i] ? :kept : :modified
        state.replace([old_i + 1, new_i + 1, lcs_idx + 1])
        [action, old_i, new_i]
      end

      def self.step_add(state)
        new_i = state[1]
        state[1] = new_i + 1
        [:added, nil, new_i]
      end

      def self.step_remove(state)
        old_i = state[0]
        state[0] = old_i + 1
        [:removed, old_i, nil]
      end

      def self.step_unmatched(old_seq, new_seq, state)
        old_i, new_i = state
        if old_i < old_seq.size && new_i < new_seq.size
          step_both(state, [:modified, old_i, new_i])
        elsif old_i < old_seq.size
          step_remove(state)
        else
          step_add(state)
        end
      end

      def self.step_both(state, tuple)
        state[0] += 1
        state[1] += 1
        tuple
      end
    end
  end
end
