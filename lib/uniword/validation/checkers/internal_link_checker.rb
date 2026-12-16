# frozen_string_literal: true

# LinkChecker autoloaded via lib/uniword/validation.rb

module Uniword
  module Validation
    module Checkers
      # Validates internal bookmark links and anchors.
      #
      # Responsibility: Validate internal document bookmarks exist.
      # Single Responsibility: Internal link validation only.
      #
      # Verifies:
      # - Bookmark targets exist in document
      # - Anchor names are valid
      # - Case sensitivity (configurable)
      #
      # Configuration options:
      # - case_sensitive: Whether bookmark names are case-sensitive
      # - check_heading_links: Whether to check heading bookmark references
      #
      # @example Create and use checker
      #   checker = InternalLinkChecker.new(config: {
      #     case_sensitive: false
      #   })
      #   result = checker.check(hyperlink, document)
      class InternalLinkChecker < LinkChecker
        # Default configuration values
        DEFAULTS = {
          case_sensitive: false,
          check_heading_links: true,
        }.freeze

        # Check if this checker can validate the given link.
        #
        # @param link [Object] The link to check
        # @return [Boolean] true if link has an anchor but no URL
        #
        # @example
        #   checker.can_check?(hyperlink) # => true
        def can_check?(link)
          return false unless enabled?
          return false unless attribute?(link, :anchor)

          # Internal links have anchor but no URL
          link.anchor && !(attribute?(link, :url) && link.url)
        end

        # Validate the internal link.
        #
        # @param link [Object] The link to validate
        # @param document [Object] The document containing bookmarks
        # @return [ValidationResult] The validation result
        #
        # @example
        #   result = checker.check(hyperlink, document)
        def check(link, document = nil)
          return ValidationResult.unknown(link, "Checker disabled") unless enabled?
          unless document
            return ValidationResult.warning(link, "Cannot validate without document context")
          end

          anchor = link.anchor
          return ValidationResult.failure(link, "No anchor specified") unless anchor

          bookmarks = extract_bookmarks(document)
          bookmark_result(link, anchor, bookmarks)
        end

        private

        def attribute?(object, name)
          object.is_a?(Lutaml::Model::Serializable) &&
            object.class.attributes.key?(name)
        end

        def bookmark_result(link, anchor, bookmarks)
          if bookmark_exists?(anchor, bookmarks)
            ValidationResult.success(
              link,
              metadata: { anchor: anchor, bookmark_count: bookmarks.size },
            )
          else
            missing_bookmark_result(link, anchor, bookmarks)
          end
        end

        def missing_bookmark_result(link, anchor, bookmarks)
          suggestions = find_similar_bookmarks(anchor, bookmarks)
          message = "Bookmark not found: #{anchor}"
          message += ". Did you mean: #{suggestions.join(', ')}?" if suggestions.any?

          ValidationResult.failure(
            link,
            message,
            metadata: { anchor: anchor, suggestions: suggestions },
          )
        end

        # Extract bookmarks from document.
        #
        # @param document [Object] The document
        # @return [Array<String>] Bookmark names
        def extract_bookmarks(document)
          bookmarks = document_bookmarks(document)
          if config_value(:check_heading_links, DEFAULTS[:check_heading_links])
            bookmarks += extract_heading_bookmarks(document)
          end
          bookmarks.compact.uniq
        end

        def document_bookmarks(document)
          return [] unless document.is_a?(Uniword::Wordprocessingml::DocumentRoot)

          case document.bookmarks
          when Hash then document.bookmarks.keys.map(&:to_s)
          when Array then document.bookmarks.map { |b| bookmark_name(b) }
          else []
          end
        end

        def bookmark_name(bookmark)
          if attribute?(bookmark, :name)
            bookmark.name
          else
            bookmark.to_s
          end
        end

        # Extract heading bookmarks from document.
        #
        # @param document [Object] The document
        # @return [Array<String>] Heading bookmark names
        def extract_heading_bookmarks(document)
          return [] unless document.is_a?(Uniword::Wordprocessingml::DocumentRoot)

          document.paragraphs.select do |p|
            p.style&.to_s&.match?(/^Heading/)
          end.filter_map do |p|
            heading_to_bookmark(p.text)
          end
        end

        # Convert heading text to bookmark name.
        #
        # @param text [String] Heading text
        # @return [String] Bookmark name
        def heading_to_bookmark(text)
          text.to_s.downcase.gsub(/[^a-z0-9_-]/, "_")
        end

        # Check if bookmark exists in list.
        #
        # @param anchor [String] Anchor name
        # @param bookmarks [Array<String>] Available bookmarks
        # @return [Boolean] true if bookmark exists
        def bookmark_exists?(anchor, bookmarks)
          case_sensitive = config_value(:case_sensitive,
                                        DEFAULTS[:case_sensitive])

          if case_sensitive
            bookmarks.include?(anchor)
          else
            bookmarks.any? { |b| b.casecmp?(anchor) }
          end
        end

        # Find similar bookmarks for suggestions.
        #
        # @param anchor [String] Anchor name
        # @param bookmarks [Array<String>] Available bookmarks
        # @return [Array<String>] Similar bookmark names
        def find_similar_bookmarks(anchor, bookmarks)
          case_sensitive = config_value(:case_sensitive,
                                        DEFAULTS[:case_sensitive])
          anchor_norm = case_sensitive ? anchor : anchor.downcase

          # Find bookmarks that partially match
          # Limit to 3 suggestions
          bookmarks.select do |b|
            b_norm = case_sensitive ? b : b.downcase
            b_norm.include?(anchor_norm) || anchor_norm.include?(b_norm)
          end.take(3)
        end
      end
    end
  end
end
