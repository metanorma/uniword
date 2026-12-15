# frozen_string_literal: true

require "pathname"
# LinkChecker autoloaded via lib/uniword/validation.rb

module Uniword
  module Validation
    module Checkers
      # Validates file reference links.
      #
      # Responsibility: Validate referenced files exist on filesystem.
      # Single Responsibility: File reference validation only.
      #
      # Verifies:
      # - Referenced files exist
      # - File paths are valid
      # - Relative and absolute paths (configurable)
      #
      # Configuration options:
      # - base_path: Base directory for relative paths
      # - check_relative_paths: Whether to check relative file paths
      # - check_absolute_paths: Whether to check absolute file paths
      #
      # @example Create and use checker
      #   checker = FileReferenceChecker.new(config: {
      #     base_path: '/documents'
      #   })
      #   result = checker.check(file_link, document)
      class FileReferenceChecker < LinkChecker
        # Default configuration values
        DEFAULTS = {
          base_path: ".",
          check_relative_paths: true,
          check_absolute_paths: true,
        }.freeze

        # Check if this checker can validate the given link.
        #
        # @param link [Object] The link to check
        # @return [Boolean] true if link is a file reference
        #
        # @example
        #   checker.can_check?(file_link) # => true
        def can_check?(link)
          return false unless enabled?
          return looks_like_file_path?(link) if link.is_a?(String)
          return false unless link.is_a?(Lutaml::Model::Serializable)

          can_check_serializable?(link)
        end

        def can_check_serializable?(link)
          if link.class.attributes.key?(:url)
            url = link.url
            url && looks_like_file_path?(url)
          else
            link.class.attributes.key?(:path)
          end
        end

        # Validate the file reference.
        #
        # @param link [Object] The link to validate
        # @param document [Object] The document (used for context)
        # @return [ValidationResult] The validation result
        #
        # @example
        #   result = checker.check(file_link)
        def check(link, document = nil)
          return ValidationResult.unknown(link, "Checker disabled") unless enabled?

          file_path = extract_file_path(link)
          return ValidationResult.failure(link, "No file path specified") unless file_path

          resolved_path = resolve_path(file_path, document)
          warning = path_type_warning(link, resolved_path)
          return warning if warning

          file_result(link, file_path, resolved_path)
        rescue StandardError => e
          check_error_result(link, e)
        end

        def path_type_warning(link, resolved_path)
          if resolved_path.absolute?
            return absolute_path_warning(link)
          end

          relative_path_warning(link)
        end

        def absolute_path_warning(link)
          return if config_value(:check_absolute_paths,
                                 DEFAULTS[:check_absolute_paths])

          ValidationResult.warning(link, "Absolute path checking disabled")
        end

        def relative_path_warning(link)
          return if config_value(:check_relative_paths,
                                 DEFAULTS[:check_relative_paths])

          ValidationResult.warning(link, "Relative path checking disabled")
        end

        def file_result(link, file_path, resolved_path)
          metadata = { path: file_path, resolved_path: resolved_path.to_s }
          if File.exist?(resolved_path)
            metadata[:type] = File.directory?(resolved_path) ? "directory" : "file"
            ValidationResult.success(link, metadata: metadata)
          else
            ValidationResult.failure(link, "File not found: #{file_path}",
                                     metadata: metadata)
          end
        end

        def check_error_result(link, error)
          ValidationResult.failure(
            link,
            "Error checking file: #{error.message}",
            metadata: { error: error.class.name },
          )
        end

        private

        # Extract file path from link object.
        #
        # @param link [Object] The link object
        # @return [String, nil] File path
        def extract_file_path(link)
          return link if link.is_a?(String)
          return nil unless link.is_a?(Lutaml::Model::Serializable)
          return link.path if link.class.attributes.key?(:path)
          return nil unless link.class.attributes.key?(:url)

          strip_file_protocol(link.url)
        end

        def strip_file_protocol(url)
          return url unless url&.start_with?("file://")

          url.sub(%r{^file://}, "")
        end

        # Resolve file path (handle relative paths).
        #
        # @param file_path [String] The file path
        # @param document [Object] The document (for context)
        # @return [Pathname] Resolved path
        def resolve_path(file_path, document)
          path = Pathname.new(file_path)

          # If already absolute, return as-is
          return path if path.absolute?

          # Resolve relative path
          base_path = determine_base_path(document)
          Pathname.new(base_path).join(path)
        end

        # Determine base path for resolution.
        #
        # @param document [Object] The document
        # @return [String] Base path
        def determine_base_path(document)
          # Try to get document's directory
          if document.is_a?(Lutaml::Model::Serializable) && document.class.attributes.key?(:file_path)
            File.dirname(document.file_path)
          else
            # Use configured base path
            config_value(:base_path, DEFAULTS[:base_path])
          end
        end

        # Check if string looks like a file path.
        #
        # @param str [String] The string to check
        # @return [Boolean] true if looks like file path
        def looks_like_file_path?(str)
          return false unless str.is_a?(String)
          return false if str.empty? || str.match?(%r{^https?://})
          return true if str.start_with?("file://")

          str.match?(%r{[/\\]|\.\w{1,10}$})
        end
      end
    end
  end
end
