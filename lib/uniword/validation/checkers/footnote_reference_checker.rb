# frozen_string_literal: true

# LinkChecker autoloaded via lib/uniword/validation.rb

module Uniword
  module Validation
    module Checkers
      # Validates footnote and endnote references.
      #
      # Responsibility: Validate footnote references point to existing notes.
      # Single Responsibility: Footnote reference validation only.
      #
      # Verifies:
      # - Footnote/endnote targets exist in document
      # - Reference IDs are valid
      #
      # Configuration options:
      # - check_targets_exist: Whether to verify footnote targets exist
      #
      # @example Create and use checker
      #   checker = FootnoteReferenceChecker.new(config: {
      #     check_targets_exist: true
      #   })
      #   result = checker.check(footnote_ref, document)
      class FootnoteReferenceChecker < LinkChecker
        # Default configuration values
        DEFAULTS = {
          check_targets_exist: true,
        }.freeze

        # Check if this checker can validate the given link.
        #
        # @param link [Object] The link to check
        # @return [Boolean] true if link is a footnote reference
        #
        # @example
        #   checker.can_check?(footnote_ref) # => true
        def can_check?(link)
          return false unless enabled?
          return false unless link.is_a?(Lutaml::Model::Serializable)

          link_has_note_attribute?(link)
        end

        def link_has_note_attribute?(link)
          attributes = link.class.attributes
          attributes.key?(:footnote_id) || attributes.key?(:endnote_id) ||
            (attributes.key?(:type) && %i[footnote endnote].include?(link.type))
        end

        # Validate the footnote reference.
        #
        # @param link [Object] The link to validate
        # @param document [Object] The document containing footnotes
        # @return [ValidationResult] The validation result
        #
        # @example
        #   result = checker.check(footnote_ref, document)
        def check(link, document = nil)
          early = check_preconditions(link, document)
          return early if early

          note_id = extract_note_id(link)
          return ValidationResult.failure(link, "No footnote ID specified") unless note_id

          note_result(link, note_id, document)
        end

        def check_preconditions(link, document)
          return ValidationResult.unknown(link, "Checker disabled") unless enabled?

          unless config_value(:check_targets_exist, DEFAULTS[:check_targets_exist])
            return ValidationResult.warning(link, "Footnote target checking disabled")
          end
          return ValidationResult.warning(link, "Cannot validate without document context") unless document

          nil
        end

        def note_result(link, note_id, document)
          note_type = determine_note_type(link)
          notes = extract_notes(document, note_type)
          metadata = { note_id: note_id, note_type: note_type }
          if note_exists?(note_id, notes)
            ValidationResult.success(link, metadata: metadata.merge(note_count: notes.size))
          else
            ValidationResult.failure(link, not_found_message(note_type, note_id),
                                     metadata: metadata.merge(available_notes: notes.keys))
          end
        end

        def not_found_message(note_type, note_id)
          "#{note_type.to_s.capitalize} not found: #{note_id}"
        end

        private

        # Extract note ID from link object.
        #
        # @param link [Object] The link object
        # @return [String, Integer, nil] Note ID
        def extract_note_id(link)
          return nil unless link.is_a?(Lutaml::Model::Serializable)

          attributes = link.class.attributes
          return link.footnote_id if attributes.key?(:footnote_id)
          return link.endnote_id if attributes.key?(:endnote_id)
          return link.id if attributes.key?(:id)

          nil
        end

        # Determine note type (footnote or endnote).
        #
        # @param link [Object] The link object
        # @return [Symbol] Note type (:footnote or :endnote)
        def determine_note_type(link)
          if link.is_a?(Lutaml::Model::Serializable) && link.class.attributes.key?(:type)
            link.type
          elsif link.is_a?(Lutaml::Model::Serializable) && link.class.attributes.key?(:endnote_id)
            :endnote
          else
            :footnote
          end
        end

        # Extract footnotes or endnotes from document.
        #
        # @param document [Object] The document
        # @param note_type [Symbol] Type of note (:footnote or :endnote)
        # @return [Hash] Notes indexed by ID
        def extract_notes(document, note_type)
          return {} unless document.is_a?(Uniword::Wordprocessingml::DocumentRoot)

          collection = note_type == :endnote ? document.endnotes : document.footnotes
          notes_by_id(collection)
        end

        def notes_by_id(collection)
          case collection
          when Hash
            collection
          when Array
            collection.to_h { |note| [note_id_key(note), note] }
          else
            {}
          end
        end

        def note_id_key(note)
          if note.is_a?(Lutaml::Model::Serializable) && note.class.attributes.key?(:id)
            note.id
          else
            note.to_s
          end
        end

        # Check if note exists in collection.
        #
        # @param note_id [String, Integer] Note ID
        # @param notes [Hash] Available notes
        # @return [Boolean] true if note exists
        def note_exists?(note_id, notes)
          # Try both as-is and as string/integer
          notes.key?(note_id) ||
            notes.key?(note_id.to_s) ||
            notes.key?(note_id.to_i)
        end
      end
    end
  end
end
