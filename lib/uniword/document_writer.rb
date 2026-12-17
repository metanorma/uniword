# frozen_string_literal: true

module Uniword
  # Writer for saving Document instances to files.
  #
  # Responsibility: Handle document persistence operations.
  # Follows Single Responsibility Principle - writing logic separated from
  # Document class itself.
  #
  # @example Save document
  #   writer = Uniword::DocumentWriter.new(document)
  #   writer.save("output.docx")
  #
  # @example Save with specific format
  #   writer.save("output.mhtml", format: :mhtml)
  class DocumentWriter
    # @return [Wordprocessingml::DocumentRoot] The document to write
    attr_reader :document

    FORMAT_EXTENSIONS = {
      ".docx" => :docx,
      ".docm" => :docm,
      ".dotx" => :dotx,
      ".dotm" => :dotm,
      ".html" => :html,
      ".mhtml" => :mhtml,
      ".mht" => :mhtml,
      ".doc" => :mhtml,
    }.freeze

    # Initialize a new DocumentWriter.
    #
    # @param document [Wordprocessingml::DocumentRoot] The document to write
    # @raise [ArgumentError] if document is invalid
    #
    # @example Create writer
    #   writer = DocumentWriter.new(document)
    def initialize(document)
      validate_document(document)
      @document = document
    end

    # Save the document to a file.
    #
    # @param path [String] The output file path
    # @param format [Symbol] The format (:auto, :docx, :mhtml)
    # @param profile [Docx::Profile, nil] Profile for reconciliation
    # @param validate [Boolean, nil] Run the package integrity gate before
    #   writing; nil falls back to Uniword.configuration.validate_on_save.
    #   Not applicable to :mhtml (MIME, not an OPC/ZIP package — there are
    #   no content types, relationships parts, or ZIP entries to check).
    # @return [void]
    # @raise [ArgumentError] if path is invalid
    # @raise [ArgumentError] if format is not supported
    # @raise [Uniword::ValidationError] when the gate is enabled and the
    #   generated package content is invalid
    #
    # @example Save as DOCX
    #   writer.save("output.docx")
    #
    # @example Save with explicit format
    #   writer.save("output.mht", format: :mhtml)
    def save(path, format: :auto, profile: nil, validate: nil)
      validate_path(path)

      if path == "-"
        write_stdout(format, validate)
        return
      end

      format = infer_format(path) if format == :auto
      write(format, path, profile, validate)
    end

    # Render the document as a standalone HTML string.
    #
    # @return [String] HTML document
    def html_document
      Transformation::OoxmlToHtmlConverter.document_to_html(document)
    end

    # Infer the format from file extension.
    #
    # @param path [String] The file path
    # @return [Symbol] The inferred format (:docx, :mhtml, :html)
    # @raise [ArgumentError] if format cannot be inferred
    #
    # @example Infer format
    #   format = writer.infer_format("output.docx")
    #   # => :docx
    def infer_format(path)
      extension = File.extname(path).downcase
      FORMAT_EXTENSIONS.fetch(extension) do
        raise ArgumentError,
              "Cannot infer format from extension: #{extension}. " \
              "Supported extensions: .docx, .docm, .dotx, .dotm, " \
              ".html, .mhtml, .mht, .doc"
      end
    end

    # Write the document to a stream (StringIO).
    # Compatible with docx gem API
    #
    # @param stream [IO, StringIO] The output stream
    # @param format [Symbol] The format (:docx, :mhtml)
    # @param validate [Boolean, nil] Run the package integrity gate before
    #   writing; nil falls back to Uniword.configuration.validate_on_save
    # @return [void]
    #
    # @example Write to StringIO
    #   io = StringIO.new
    #   writer.write_to_stream(io)
    #   io.rewind
    #   content = io.read
    def write_to_stream(stream, format: :docx, validate: nil)
      require "tempfile"

      temp_file = Tempfile.new(["uniword_stream", ".#{format}"], binmode: true)
      begin
        save(temp_file.path, format: format, validate: validate)
        stream.write(File.binread(temp_file.path))
      ensure
        temp_file.close
        temp_file.unlink
      end
    end

    private

    def write_stdout(format, validate)
      format = :docx if format == :auto
      write_to_stream($stdout, format: format, validate: validate)
    end

    def write(format, path, profile, validate)
      case format
      when :docx, :docm then write_docx(path, profile, validate)
      when :dotx, :dotm then write_dotx(path, profile, validate)
      when :mhtml then write_mhtml(path)
      when :html then write_html(path)
      else raise ArgumentError, "No handler registered for format: #{format.inspect}"
      end
    end

    def write_docx(path, profile, validate)
      Docx::Package.to_file(document, path, profile: profile, validate: validate)
    end

    def write_dotx(path, profile, validate)
      Ooxml::DotxPackage.to_file(document, path, profile: profile, validate: validate)
    end

    def write_mhtml(path)
      Mhtml::MhtmlPackage.to_file(document, path)
    end

    def write_html(path)
      File.write(path, html_document)
    end

    # Validate the document.
    #
    # Accepts both the aliased Document class and the full Generated class.
    #
    # @param doc [Object] The document to validate
    # @return [void]
    # @raise [ArgumentError] if document is invalid
    def validate_document(doc)
      raise ArgumentError, "Document cannot be nil" if doc.nil?
      return if doc.is_a?(Uniword::DocumentInput)

      raise ArgumentError, "Must be a Document instance"
    end

    # Validate the output path.
    #
    # @param path [String] The path to validate
    # @return [void]
    # @raise [ArgumentError] if path is invalid
    def validate_path(path)
      raise ArgumentError, "Path cannot be nil" if path.nil?
      raise ArgumentError, "Path cannot be empty" if path.empty?
    end
  end
end
