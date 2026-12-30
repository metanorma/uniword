# frozen_string_literal: true

require "zip"
require "fileutils"

module Uniword
  module Infrastructure
    # Packages content into ZIP archives (e.g., DOCX files).
    #
    # Responsibility: Handle ZIP file creation and packaging operations.
    # Does NOT handle: Document serialization or format-specific logic.
    #
    # DOCX files are ZIP archives containing XML files and media.
    # This class provides low-level ZIP packaging functionality.
    #
    # @example Package content into a DOCX file
    #   packager = Uniword::Infrastructure::ZipPackager.new
    #   content = {
    #     "word/document.xml" => xml_content,
    #     "[Content_Types].xml" => types_content
    #   }
    #   packager.package(content, "output.docx")
    class ZipPackager
      # Package content into a ZIP file.
      #
      # @param content [Hash<String, String>] Hash mapping file paths to contents
      # @param output_path [String] The path for the output ZIP file
      # @return [void]
      # @raise [ArgumentError] if arguments are invalid
      #
      # @note On Windows, Zip::File::CREATE mode fails when target exists
      # because Rubyzip tries to atomically rename a temp file over it.
      # We use a temp file approach to avoid this issue.
      def package(content, output_path)
        validate_content(content)
        validate_output_path(output_path)

        with_deflate_flake_retry do
          write_archive(content, output_path)
        end
      end

      # Add a file to an existing ZIP archive.
      #
      # @param zip_path [String] The path to the ZIP file
      # @param entry_path [String] The path for the file within the ZIP
      # @param entry_content [String] The content to add
      # @return [void]
      # @raise [ArgumentError] if arguments are invalid
      #
      # @note On Windows, we must close the original ZIP handle before
      # attempting to overwrite it. We extract content first, then close
      # the handle, then package to a temp file and move.
      def add_file(zip_path, entry_path, entry_content)
        validate_zip_path(zip_path)
        raise ArgumentError, "Entry path cannot be nil" if entry_path.nil?
        raise ArgumentError, "Entry path cannot be empty" if entry_path.empty?

        content = read_zip_content(zip_path)
        content[entry_path] = entry_content
        write_to_zip_file(content, zip_path)
      end

      def read_zip_content(zip_path)
        content = {}
        Zip::File.open(zip_path) do |zip_file|
          zip_file.each do |entry|
            next if entry.directory?

            content[entry.name] = entry.get_input_stream(&:read)
          end
        end
        content
      end

      # Remove a file from a ZIP archive.
      #
      # @param zip_path [String] The path to the ZIP file
      # @param entry_path [String] The path of the file to remove
      # @return [Boolean] true if file was removed, false if not found
      # @raise [ArgumentError] if arguments are invalid
      #
      # @note On Windows, we must close the original ZIP handle before
      # attempting to overwrite it. We extract content first, then close
      # the handle, then write to a temp file and move.
      def remove_file(zip_path, entry_path)
        validate_zip_path(zip_path)

        content, found = read_zip_content_without(zip_path, entry_path)
        return false unless found

        write_to_zip_file(content, zip_path)
        true
      end

      def read_zip_content_without(zip_path, entry_path)
        content = {}
        found = false
        Zip::File.open(zip_path) do |zip_file|
          zip_file.each do |entry|
            next if entry.directory?

            found ||= entry.name == entry_path
            content[entry.name] = entry.get_input_stream(&:read) unless entry.name == entry_path
          end
        end
        [content, found]
      end

      private

      # Retry once on Zlib::BufError with a completely fresh archive
      # write. Ruby's zlib wrapper raises this spuriously when the
      # GVL-released deflate run is interrupted by a signal; no released
      # Ruby or zlib gem carries the fix (ruby/ruby d848052e is
      # master-only, uniword#105). The archive is rebuilt from the
      # content hash, so a retry cannot mask real defects: genuinely
      # unserializable content fails identically on the second attempt.
      def with_deflate_flake_retry
        yield
      rescue Zlib::BufError => e
        Uniword.logger.warn(
          "ZipPackager: Zlib::BufError (#{e.message}); retrying with " \
          "a fresh deflate stream",
        )
        yield
      end

      # Write the archive to a temp file, then move it into place.
      #
      # @param content [Hash<String, String>] paths to contents
      # @param output_path [String] final archive path
      # @return [void]
      def write_archive(content, output_path)
        FileUtils.mkdir_p(File.dirname(output_path))

        # Use Zip::OutputStream directly (not Zip::File) so that Entry objects
        # with internal_file_attributes=0 are preserved through serialization.
        # Zip::File wraps entries in StreamableStream which is NOT kind_of?(Entry),
        # causing put_next_entry to discard our Entry and create a fresh one.
        temp_path = "#{output_path}.#{Process.pid}.tmp"
        write_archive_via_temp(content, output_path, temp_path)
      end

      def write_archive_via_temp(content, output_path, temp_path)
        ordered_content = order_content(content)
        fixed_time = deterministic_timestamp

        begin
          write_entries_to_stream(temp_path, ordered_content, fixed_time)
          move_temp_to_output(temp_path, output_path)
        ensure
          remove_temp_file(temp_path)
        end
      end

      # Stream every entry into a fresh Zip::OutputStream.
      #
      # @param temp_path [String] archive being written
      # @param entries [Hash<String, String>] paths to contents
      # @param fixed_time [Time, nil] deterministic timestamp, or nil
      # @return [void]
      def write_entries_to_stream(temp_path, entries, fixed_time)
        with_zip64_disabled do
          Zip::OutputStream.open(temp_path) do |zos|
            entries.each do |entry_path, entry_content|
              write_stream_entry(zos, temp_path, entry_path, entry_content, fixed_time)
            end
          end
        end
      end

      def with_zip64_disabled
        was_zip64 = Zip.write_zip64_support
        Zip.write_zip64_support = false
        yield
      ensure
        Zip.write_zip64_support = was_zip64
      end

      def write_stream_entry(zos, temp_path, entry_path, entry_content, fixed_time)
        entry = build_zip_entry(temp_path, entry_path, fixed_time)
        zos.put_next_entry(entry)
        zos.write(encode_entry_content(entry_content))
      end

      def build_zip_entry(temp_path, entry_path, fixed_time)
        entry = Zip::Entry.new(temp_path, entry_path.to_s)
        entry.internal_file_attributes = 0
        entry.external_file_attributes = 0
        entry.fstype = Zip::FSTYPE_FAT
        entry.time = fixed_time if fixed_time
        entry
      end

      # @param entry_content [String]
      # @return [String] UTF-8 content, or binary content unchanged
      def encode_entry_content(entry_content)
        if entry_content.encoding == Encoding::ASCII_8BIT
          entry_content
        else
          entry_content.encode("UTF-8", invalid: :replace, undef: :replace)
        end
      end

      # When `Uniword.configuration.deterministic_output` is true,
      # reorder entries (priority for OPC-required first, alphabetical
      # for the rest). Otherwise return content unchanged (insertion
      # order, which matches Word's behavior).
      #
      # @param content [Hash<String, String>]
      # @return [Hash<String, String>] ordered hash
      def order_content(content)
        return content unless Uniword.configuration.deterministic_output

        ordered_keys = Docx::DeterministicOutput.reorder_entries(content.keys)
        ordered_keys.to_h { |k| [k, content[k]] }
      end

      # Fixed timestamp for deterministic mode; nil otherwise.
      #
      # @return [Time, nil]
      def deterministic_timestamp
        return nil unless Uniword.configuration.deterministic_output

        Docx::DeterministicOutput::FIXED_TIMESTAMP
      end

      # Write content to a ZIP file using a temp file and atomic move.
      # This avoids Windows file locking issues by ensuring we never
      # write directly to the target file while it might be open.
      #
      # @param content [Hash<String, String>] Hash mapping file paths to contents
      # @param output_path [String] The path for the output ZIP file
      # @return [void]
      def write_to_zip_file(content, output_path)
        with_deflate_flake_retry do
          temp_path = "#{output_path}.#{Process.pid}.#{rand(1000)}.tmp"

          begin
            write_entries_to_stream(temp_path, content, nil)

            move_temp_to_output(temp_path, output_path)
          ensure
            remove_temp_file(temp_path)
          end
        end
      end

      def move_temp_to_output(temp_path, output_path)
        retries = 10
        begin
          copy_temp_to_output(temp_path, output_path)
        rescue Errno::EACCES
          retries -= 1
          raise unless retries.positive?

          sleep(0.5)
          retry
        end
      end

      def copy_temp_to_output(temp_path, output_path)
        FileUtils.rm_f(output_path)
        sleep(0.5)
        File.binwrite(output_path, File.binread(temp_path))
        FileUtils.rm_f(temp_path)
      end

      # Best-effort temp file removal with Windows-safe retries. AV
      # scanners and the indexer briefly hold newly-written files; a
      # single `FileUtils.rm_f` can return EACCES and leak the temp.
      def remove_temp_file(temp_path)
        return unless defined?(temp_path) && temp_path && File.exist?(temp_path)

        remove_temp_file_with_retry(temp_path, 5)
      end

      def remove_temp_file_with_retry(temp_path, retries)
        FileUtils.rm_f(temp_path)
      rescue Errno::EACCES
        retries -= 1
        if retries.positive?
          sleep(0.3)
          retry
        end
      end

      # Validate the content hash.
      #
      # @param content [Object] The content to validate
      # @return [void]
      # @raise [ArgumentError] if content is invalid
      def validate_content(content)
        raise ArgumentError, "Content cannot be nil" if content.nil?
        raise ArgumentError, "Content must be a Hash" unless content.is_a?(Hash)
        raise ArgumentError, "Content cannot be empty" if content.empty?

        content.each do |path, data|
          validate_content_entry(path, data)
        end
      end

      def validate_content_entry(path, data)
        raise ArgumentError, "Entry path cannot be nil" if path.nil?
        raise ArgumentError, "Entry path cannot be empty" if path.empty?
        return unless data.nil?

        raise ArgumentError, "Entry content cannot be nil for #{path}"
      end

      # Validate the output path.
      #
      # @param path [String] The path to validate
      # @return [void]
      # @raise [ArgumentError] if path is invalid
      def validate_output_path(path)
        raise ArgumentError, "Output path cannot be nil" if path.nil?
        raise ArgumentError, "Output path cannot be empty" if path.empty?

        dir = File.dirname(path)
        return unless File.exist?(dir)
        return if File.directory?(dir)

        raise ArgumentError, "Parent path is not a directory: #{dir}"
      end

      # Validate the ZIP path for modification operations.
      #
      # @param path [String] The path to validate
      # @return [void]
      # @raise [ArgumentError] if path is invalid
      def validate_zip_path(path)
        raise ArgumentError, "ZIP path cannot be nil" if path.nil?
        raise ArgumentError, "ZIP path cannot be empty" if path.empty?
      end
    end
  end
end
