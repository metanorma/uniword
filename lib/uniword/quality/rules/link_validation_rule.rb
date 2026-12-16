# frozen_string_literal: true

module Uniword
  module Quality
    # Checks for broken or invalid links.
    #
    # Responsibility: Validate hyperlinks in document.
    # Single Responsibility - only checks link validity.
    #
    # Validates:
    # - Internal links point to valid bookmarks
    # - External links have proper format
    # - Links are not broken (optional network check)
    #
    # @example Configuration
    #   link_validation:
    #     enabled: true
    #     check_internal: true
    #     check_external: false
    class LinkValidationRule < QualityRule
      def initialize(config = {})
        super
        @check_internal = @config.fetch(:check_internal, true)
        @check_external = @config.fetch(:check_external, false)
      end

      # Check document for link validation violations
      #
      # @param document [Document] The document to check
      # @return [Array<QualityViolation>] List of violations found
      def check(document)
        violations = []
        link_count = 0
        document.paragraphs.each_with_index do |para, para_index|
          para.hyperlinks.each do |link|
            link_count += 1
            collect_link_violations(violations, link, document, para_index, link_count)
          end
        end
        violations
      end

      def collect_link_violations(violations, link, document, para_index, link_count)
        internal = internal_link_violation(link, document, para_index, link_count)
        violations << internal if internal
        external = external_link_violation(link, para_index, link_count)
        violations << external if external
      end

      # Returns the internal-link violation for a link, or nil when valid.
      def internal_link_violation(link, document, para_index, link_count)
        unless @check_internal && internal_link?(link) && !valid_internal_link?(link, document)
          return nil
        end

        create_violation(
          severity: :error,
          message: "Internal link #{link_count} references non-existent bookmark '#{link.anchor}'",
          location: "Paragraph #{para_index + 1}, Link #{link_count}",
          element: link,
        )
      end

      # Returns the external-link violation for a link, or nil when valid.
      def external_link_violation(link, para_index, link_count)
        url = link_url(link)
        return nil unless @check_external && external_link?(link) && !valid_url?(url)

        create_violation(
          severity: :warning,
          message: "External link #{link_count} has invalid URL format: '#{url}'",
          location: "Paragraph #{para_index + 1}, Link #{link_count}",
          element: link,
        )
      end

      private

      # Check if link is internal (bookmark reference)
      #
      # @param link [Hyperlink] The link to check
      # @return [Boolean] true if internal link
      def internal_link?(link)
        attribute?(link, :anchor) && !link.anchor.nil? && !link.anchor.empty?
      end

      # Check if link is external (URL)
      #
      # @param link [Hyperlink] The link to check
      # @return [Boolean] true if external link
      def external_link?(link)
        return false unless link
        return true if external_id_link?(link)

        external_target_link?(link)
      end

      # Relationship-based external link: has an id and is not an internal
      # bookmark anchor.
      def external_id_link?(link)
        attribute?(link, :id) && !link.id.nil? && !link.id.empty? && !internal_link?(link)
      end

      # Target-based external link: has a non-empty target not starting with "#".
      def external_target_link?(link)
        return false unless attribute?(link, :target)

        target = link.target
        return false if target.nil? || target.empty?

        !target.start_with?("#")
      end

      def attribute?(link, name)
        link.is_a?(Lutaml::Model::Serializable) && link.class.attributes.key?(name)
      end

      # Validate internal link points to existing bookmark
      #
      # @param link [Hyperlink] The link to validate
      # @param document [Document] The document
      # @return [Boolean] true if bookmark exists
      def valid_internal_link?(link, document)
        return true unless link.anchor

        # Get bookmarks from document (may be nil)
        bookmarks = document.bookmarks
        return false if bookmarks.nil? || bookmarks.empty?

        # Check if bookmark exists in document
        bookmarks.key?(link.anchor) ||
          bookmarks.key?(link.anchor.to_sym)
      end

      # Get URL from link
      #
      # @param link [Hyperlink] The link to get URL from
      # @return [String, nil] The URL or nil
      def link_url(link)
        # External links use id attribute (relationship ID) or target
        link.is_a?(Lutaml::Model::Serializable) && link.class.attributes.key?(:target) ? link.target : link.id
      end

      # Validate URL format
      #
      # @param url [String] The URL to validate
      # @return [Boolean] true if URL format is valid
      def valid_url?(url)
        return false if url.nil? || url.empty?

        # Basic URL format validation
        # Accepts http://, https://, mailto:, ftp://, etc.
        uri_pattern = %r{\A(https?|ftp|mailto)://}i
        url.match?(uri_pattern) || url.start_with?("mailto:")
      end
    end
  end
end
