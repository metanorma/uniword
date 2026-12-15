# frozen_string_literal: true

require "thor"

module Uniword
  # Headers/Footers subcommand for Uniword CLI.
  #
  # Manages document headers and footers with support for
  # default, first-page, and even-page types.
  class HeadersCLI < Thor
    include CLIHelpers

    desc "list FILE", "List headers and footers"
    long_desc <<~DESC
      Display all headers and footers in a document.

      Examples:
        $ uniword headers list document.docx
        $ uniword headers list document.docx --json
    DESC
    option :json, desc: "Output as JSON", type: :boolean, default: false
    def list(path)
      manager = HeadersFooters::Manager.new(load_document(path))
      return print_json(manager) if options[:json]

      print_headers_and_footers(manager)
    rescue StandardError => e
      handle_error(e)
    end

    desc "add-header FILE TEXT", "Add a header to the document"
    long_desc <<~DESC
      Add a header with the specified text.

      Examples:
        $ uniword headers add-header document.docx "Confidential" -o out.docx
        $ uniword headers add-header document.docx "Title" --type first -o out.docx
    DESC
    option :output, aliases: "-o", required: true, type: :string
    option :type, desc: "Header type (default/first/even)",
                  type: :string, default: "default"
    def add_header(path, text)
      add_header_or_footer(:header, path, text)
    rescue StandardError => e
      handle_error(e)
    end

    desc "add-footer FILE TEXT", "Add a footer to the document"
    long_desc <<~DESC
      Add a footer with the specified text.

      Examples:
        $ uniword headers add-footer document.docx "Page 1" -o out.docx
    DESC
    option :output, aliases: "-o", required: true, type: :string
    option :type, desc: "Footer type (default/first/even)",
                  type: :string, default: "default"
    def add_footer(path, text)
      add_header_or_footer(:footer, path, text)
    rescue StandardError => e
      handle_error(e)
    end

    desc "remove FILE", "Remove headers or footers"
    long_desc <<~DESC
      Remove headers or footers by type.

      Examples:
        $ uniword headers remove document.docx --what headers --type default -o out.docx
        $ uniword headers remove document.docx --what all -o out.docx
    DESC
    option :output, aliases: "-o", required: true, type: :string
    option :what, desc: "What to remove (headers/footers/all)",
                  type: :string, default: "all"
    option :type, desc: "Type to remove (default/first/even)",
                  type: :string, default: "default"
    def remove(path)
      doc = load_document(path)
      manager = HeadersFooters::Manager.new(doc)
      remove_selected(manager)
      doc.save(options[:output])
    rescue StandardError => e
      handle_error(e)
    end

    private

    def print_json(manager)
      require "json"
      data = {
        headers: manager.list_headers,
        footers: manager.list_footers,
      }
      puts JSON.pretty_generate(data)
    end

    def print_headers_and_footers(manager)
      headers = manager.list_headers
      footers = manager.list_footers
      if headers.empty? && footers.empty?
        say "No headers or footers found.", :yellow
        return
      end

      print_section("Headers", headers)
      print_section("Footers", footers)
    end

    def print_section(label, entries)
      return if entries.empty?

      say "#{label}:", :cyan
      entries.each do |entry|
        text = entry[:empty] ? "(empty)" : truncate(entry[:text])
        say "  [#{entry[:type]}] #{text}"
      end
    end

    def add_header_or_footer(kind, path, text)
      doc = load_document(path)
      manager = HeadersFooters::Manager.new(doc)
      add_text_part(manager, kind, text)
      doc.save(options[:output])
      say_added_part(kind)
    end

    def add_text_part(manager, kind, text)
      if kind == :header
        manager.add_header(text, type: options[:type])
      else
        manager.add_footer(text, type: options[:type])
      end
    end

    def say_added_part(kind)
      say "Added #{options[:type]} #{kind} to #{options[:output]}", :green
    end

    def remove_selected(manager)
      case options[:what]
      when "headers" then remove_headers(manager)
      when "footers" then remove_footers(manager)
      when "all" then remove_all(manager)
      else invalid_what_option
      end
    end

    def remove_headers(manager)
      count = manager.remove_headers(type: options[:type])
      say "Removed #{count} header(s)", :green
    end

    def remove_footers(manager)
      count = manager.remove_footers(type: options[:type])
      say "Removed #{count} footer(s)", :green
    end

    def remove_all(manager)
      manager.clear_all
      say "Removed all headers and footers", :green
    end

    def invalid_what_option
      say "Invalid --what: #{options[:what]}. Use headers, footers, or all.", :red
      exit 1
    end

    def truncate(text, max_len = 60)
      text.length > max_len ? "#{text[0...max_len]}..." : text
    end
  end
end
