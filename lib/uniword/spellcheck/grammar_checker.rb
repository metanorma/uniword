# frozen_string_literal: true

module Uniword
  module Spellcheck
    # Simple rule-based grammar checker.
    #
    # Responsibility: Detect common grammar issues in text using
    # pattern-based rules (no external dependencies).
    #
    # Follows the Open/Closed Principle: new rules can be added by
    # creating new check methods and registering them in #rules.
    #
    # Each rule returns an array of hashes with :message, :position,
    # and :context keys.
    #
    # @example Check a sentence
    #   checker = GrammarChecker.new
    #   issues = checker.check("This is  a test.")
    #   # => [{ message: "Double space detected", position: 8, context: ... }]
    class GrammarChecker
      # Check text for grammar issues using all registered rules.
      #
      # @param text [String] The text to check
      # @return [Array<Hash>] Array of grammar issues
      def check(text)
        return [] if text.nil? || text.strip.empty?

        rules.flat_map { |rule| rule.call(text) }
      end

      private

      # List of rule methods to execute.
      #
      # @return [Array<Proc>] Rule procs that accept text and return issues
      def rules
        [
          method(:check_double_spaces),
          method(:check_repeated_words),
          method(:check_capitalization_after_period),
        ]
      end

      # Detect consecutive double (or more) spaces.
      #
      # @param text [String] The text to check
      # @return [Array<Hash>] Issues found
      def check_double_spaces(text)
        issues = []
        text.scan(/  +/) do
          start_pos = Regexp.last_match.offset(0)[0]
          issues << space_issue(text, start_pos)
        end
        issues
      end

      def space_issue(text, start_pos)
        {
          message: "Double space detected",
          position: start_pos,
          context: context_snippet(text, start_pos, start_pos,
                                   before: 10, after: 20),
        }
      end

      # Detect repeated consecutive words (case-insensitive).
      #
      # @param text [String] The text to check
      # @return [Array<Hash>] Issues found
      def check_repeated_words(text)
        issues = []
        text.scan(/\b(\w+)\s+\1\b/i) do
          issues << repeated_word_issue(text, Regexp.last_match)
        end
        issues
      end

      def repeated_word_issue(text, match)
        {
          message: "Repeated word: '#{match[1]}'",
          position: match.begin(0),
          context: context_snippet(text, match.begin(0), match.end(0)),
        }
      end

      # Detect missing capitalization after sentence-ending periods.
      #
      # Only flags when the character after ". " is a lowercase letter.
      # Ignores abbreviations (single-letter after period).
      #
      # @param text [String] The text to check
      # @return [Array<Hash>] Issues found
      def check_capitalization_after_period(text)
        issues = []
        text.scan(/\.\s+([a-z])/) do
          match = Regexp.last_match
          next if abbreviation?(text, match)

          issues << capitalization_issue(text, match)
        end
        issues
      end

      def abbreviation?(text, match)
        char_pos = match.begin(1)
        next_char = text[char_pos + 1]
        next_char&.match?(/[a-z]/) &&
          (char_pos < 2 || text[char_pos - 2] =~ /[a-z]/)
      end

      def capitalization_issue(text, match)
        {
          message: "Missing capitalization after period",
          position: match.begin(0),
          context: context_snippet(text, match.begin(0), match.end(0)),
        }
      end

      def context_snippet(text, start_pos, end_pos, before: 15, after: 15)
        context_start = [start_pos - before, 0].max
        context_end = [end_pos + after, text.length].min
        text[context_start...context_end].strip
      end
    end
  end
end
