# frozen_string_literal: true

require "thor"
require "json"

module Uniword
  # Images subcommands for Uniword CLI.
  #
  # Provides commands for listing, extracting, inserting, and removing
  # images in DOCX documents.
  #
  # Examples:
  #   $ uniword images list document.docx
  #   $ uniword images list document.docx --json
  #   $ uniword images extract document.docx ./output_images
  #   $ uniword images insert document.docx photo.png -o out.docx
  #   $ uniword images remove document.docx image1.png -o out.docx
  class ImagesCLI < Thor
    include CLIHelpers

    desc "list FILE", "List images in a document"
    long_desc <<~DESC
      Display all images embedded in a document with name, type, size,
      and dimensions.

      Examples:
        $ uniword images list document.docx
        $ uniword images list document.docx --json
    DESC
    option :json, type: :boolean, default: false, desc: "Output as JSON"
    def list(path)
      images = Images::ImageManager.new(load_document(path)).list
      if images.empty?
        say "No images found.", :yellow
      elsif options[:json]
        puts JSON.pretty_generate(images.map { |img| image_summary(img) })
      else
        print_images(images)
      end
    rescue StandardError => e
      handle_error(e)
    end

    desc "extract FILE OUTPUT_DIR", "Extract images from document"
    long_desc <<~DESC
      Extract all embedded images to a directory on disk.

      Examples:
        $ uniword images extract document.docx ./output_images
        $ uniword images extract document.docx ./output_images --verbose
    DESC
    option :verbose, aliases: "-v", desc: "Show extracted file names",
                     type: :boolean, default: false
    def extract(path, output_dir)
      manager = Images::ImageManager.new(load_document(path))
      count = manager.extract(output_dir)

      if count.positive?
        say "Extracted #{count} image(s) to #{output_dir}", :green
      else
        say "No images to extract.", :yellow
      end
    rescue StandardError => e
      handle_error(e)
    end

    desc "insert FILE IMAGE_PATH", "Insert image into document"
    long_desc <<~DESC
      Insert an image file into a DOCX document at a given paragraph
      position (appended at the end by default).

      Examples:
        $ uniword images insert document.docx photo.png -o out.docx
        $ uniword images insert document.docx logo.png -o out.docx --width 6in --height 4in
        $ uniword images insert document.docx chart.png -o out.docx --position 2
    DESC
    option :output, aliases: "-o", required: true, desc: "Output file path",
                    type: :string
    option :position, type: :numeric, desc: "Paragraph position index"
    option :width, type: :string, desc: "Width (e.g., '6in', '15cm', '400px')"
    option :height, type: :string, desc: "Height (e.g., '4in', '10cm')"
    option :description, type: :string, desc: "Alt text / description"
    def insert(path, image_path)
      validate_image_file(image_path)
      doc = load_document(path)
      manager = Images::ImageManager.new(doc)
      r_id = manager.insert(image_path, **insert_options)
      doc.save(options[:output])
      say "Inserted image (#{r_id}) into #{options[:output]}", :green
    rescue StandardError => e
      handle_error(e)
    end

    desc "remove FILE IMAGE_NAME", "Remove image from document"
    long_desc <<~DESC
      Remove an embedded image by filename from a document.

      Examples:
        $ uniword images remove document.docx image1.png -o out.docx
    DESC
    option :output, aliases: "-o", required: true, desc: "Output file path",
                    type: :string
    def remove(path, image_name)
      doc = load_document(path)
      manager = Images::ImageManager.new(doc)

      fail_missing_image(image_name) unless manager.remove(image_name)

      doc.save(options[:output])
      say "Removed '#{image_name}' from #{options[:output]}", :green
    rescue StandardError => e
      handle_error(e)
    end

    private

    def image_summary(img)
      {
        name: img.name,
        path: img.path,
        content_type: img.content_type,
        size: img.size,
        width: img.width,
        height: img.height,
      }
    end

    def print_images(images)
      say "Images (#{images.count}):", :green
      images.each_with_index do |img, idx|
        say "  #{idx + 1}. #{img.name}"
        say "     Type:  #{img.content_type}"
        say "     Size:  #{img.size} bytes#{image_dimensions(img)}"
        say "     Path:  #{img.path}"
      end
    end

    def image_dimensions(img)
      return "" unless img.width && img.height

      " #{img.width}x#{img.height}"
    end

    def insert_options
      opts = {}
      %i[position width height description].each do |key|
        value = options[key]
        opts[key] = value if value
      end
      opts
    end

    def validate_image_file(image_path)
      return if File.exist?(image_path)

      say "Image not found: #{image_path}", :red
      exit 1
    end

    def fail_missing_image(image_name)
      say "Image '#{image_name}' not found.", :red
      exit 1
    end
  end
end
