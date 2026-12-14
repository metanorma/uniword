# frozen_string_literal: true

require "thor"
require "time"
require "date"

module Uniword
  # Review subcommands for Uniword CLI.
  #
  # Provides commands for reviewing comments and tracked changes:
  # - comments: list comments in a document
  # - changes: list tracked changes (revisions) in a document
  # - accept: accept a single revision by ID
  # - reject: reject a single revision by ID
  # - accept-all: accept all tracked changes
  # - reject-all: reject all tracked changes
  # - interactive: step through changes one-by-one
  class ReviewCLI < Thor
    include CLIHelpers

    desc "comments FILE", "List all comments in a document"
    long_desc <<~DESC
      Display all comments in a document with author, date, and text.

      Examples:
        $ uniword review comments document.docx
        $ uniword review comments document.docx --verbose
        $ uniword review comments document.docx --json
    DESC
    option :verbose, aliases: "-v", desc: "Show detailed information",
                     type: :boolean, default: false
    option :json, desc: "Output as JSON (machine-readable)",
                  type: :boolean, default: false
    def comments(path)
      manager = review_manager(path)
      comment_list = manager.list_comments
      return say "No comments found.", :yellow if comment_list.empty?

      options[:json] ? print_comments_json(manager, comment_list) : print_comments(comment_list)
    rescue StandardError => e
      handle_error(e)
    end

    desc "changes FILE", "List all tracked changes in a document"
    long_desc <<~DESC
      Display all tracked changes (revisions) with type, author, and text.

      Examples:
        $ uniword review changes document.docx
        $ uniword review changes document.docx --author "John Doe"
        $ uniword review changes document.docx --type insert
        $ uniword review changes document.docx --since 2026-01-01 --json
    DESC
    option :author, desc: "Filter revisions by author", type: :string
    option :type, desc: "Filter by type (insert/delete/format_change)",
                  type: :string
    option :since, desc: "Only revisions dated on/after (ISO 8601)",
                   type: :string
    option :until, desc: "Only revisions dated on/before (ISO 8601)",
                   type: :string
    option :verbose, aliases: "-v", desc: "Show detailed information",
                     type: :boolean, default: false
    option :json, desc: "Output as JSON (machine-readable)",
                  type: :boolean, default: false
    def changes(path)
      revisions = filtered_revisions(review_manager(path))
      return say "No tracked changes found.", :yellow if revisions.empty?

      options[:json] ? print_revisions_json(revisions) : print_revisions(revisions)
    rescue StandardError => e
      handle_error(e)
    end

    desc "accept FILE [REVISION_ID]",
         "Accept a revision, or all matching filters"
    long_desc <<~DESC
      Accept a tracked change by its revision ID. Without an ID, every
      revision matching the --author/--since/--until filters is accepted
      (default: all).

      Examples:
        $ uniword review accept document.docx 3
        $ uniword review accept document.docx 3 --output accepted.docx
        $ uniword review accept document.docx --author "John Doe" -o out.docx
        $ uniword review accept document.docx --since 2026-01-01 -o out.docx
    DESC
    option :author, desc: "With no ID: only revisions by this author",
                    type: :string
    option :since, desc: "With no ID: only revisions dated on/after",
                   type: :string
    option :until, desc: "With no ID: only revisions dated on/before",
                   type: :string
    option :output, aliases: "-o", desc: "Output file (overwrites if omitted)",
                    type: :string
    def accept(path, revision_id = nil)
      apply_decisions(path, revision_id, :accept, "Accepted")
    end

    desc "reject FILE [REVISION_ID]",
         "Reject a revision, or all matching filters"
    long_desc <<~DESC
      Reject a tracked change by its revision ID. Without an ID, every
      revision matching the --author/--since/--until filters is rejected
      (default: all).

      Examples:
        $ uniword review reject document.docx 3
        $ uniword review reject document.docx 3 --output rejected.docx
        $ uniword review reject document.docx --author "John Doe" -o out.docx
    DESC
    option :author, desc: "With no ID: only revisions by this author",
                    type: :string
    option :since, desc: "With no ID: only revisions dated on/after",
                   type: :string
    option :until, desc: "With no ID: only revisions dated on/before",
                   type: :string
    option :output, aliases: "-o", desc: "Output file (overwrites if omitted)",
                    type: :string
    def reject(path, revision_id = nil)
      apply_decisions(path, revision_id, :reject, "Rejected")
    end

    desc "accept-all FILE", "Accept all tracked changes"
    long_desc <<~DESC
      Accept all tracked changes in the document.

      Examples:
        $ uniword review accept-all document.docx
        $ uniword review accept-all document.docx --output clean.docx
    DESC
    option :output, aliases: "-o", desc: "Output file (overwrites if omitted)",
                    type: :string
    def accept_all(path)
      apply_to_all(path, "Accepted", "No revisions to accept.", &:accept_all)
    rescue StandardError => e
      handle_error(e)
    end

    desc "reject-all FILE", "Reject all tracked changes"
    long_desc <<~DESC
      Reject all tracked changes in the document.

      Examples:
        $ uniword review reject-all document.docx
        $ uniword review reject-all document.docx --output reverted.docx
    DESC
    option :output, aliases: "-o", desc: "Output file (overwrites if omitted)",
                    type: :string
    def reject_all(path)
      apply_to_all(path, "Rejected", "No revisions to reject.", &:reject_all)
    rescue StandardError => e
      handle_error(e)
    end

    desc "track-changes SUBCOMMAND", "Toggle or query change tracking"
    long_desc <<~DESC
      Turn Word's Review → Track Changes toggle on or off, or query
      its current state.

      Examples:
        $ uniword review track-changes on input.docx output.docx
        $ uniword review track-changes off input.docx output.docx
        $ uniword review track-changes status input.docx
    DESC
    def track_changes(command, input_path, output_path = nil)
      doc = load_document(input_path)
      case command.to_sym
      when :on, :off then toggle_track_changes(doc, command.to_sym, output_path || input_path)
      when :status then report_tracking_state(doc)
      else unknown_track_changes_command(command)
      end
    rescue StandardError => e
      handle_error(e)
    end

    desc "interactive FILE", "Interactively review all changes"
    long_desc <<~DESC
      Step through comments and tracked changes one-by-one.
      For each item, choose to accept, reject, skip, or quit.

      Examples:
        $ uniword review interactive document.docx
    DESC
    def interactive(path)
      doc = load_document(path)
      result = interactive_session(doc).run
      return unless result[:accepted].positive? || result[:rejected].positive?

      save_output(doc, path)
      say "Document updated.", :green
    rescue StandardError => e
      handle_error(e)
    end

    private

    # Apply accept/reject to one revision ID or to all revisions
    # matching the author/date filters, then save.
    #
    # @param path [String] document path
    # @param revision_id [String, nil] single target ID (filters unused)
    # @param action [Symbol] :accept or :reject
    # @param label [String] past-tense verb for the report line
    # @return [void]
    def apply_decisions(path, revision_id, action, label)
      doc = load_document(path)
      manager = Review::ReviewManager.new(doc)
      count = decide_revisions(manager, revision_id, action)

      save_output(doc, path)
      report_decisions(label, count)
    rescue StandardError => e
      handle_error(e)
    end

    # Decides the revision with the given ID, or every revision matching
    # the filters when no ID is given. Returns how many were decided.
    def decide_revisions(manager, revision_id, action)
      return decide_filtered(manager, action) unless revision_id

      found = decide(manager, action, revision_id)
      unless found
        say "Revision '#{revision_id}' not found.", :red
        exit 1
      end
      1
    end

    def decide_filtered(manager, action)
      targets = filtered_revisions(manager)
      # Capture the count first: deciding a revision splices it out
      # of the facade's list, which `targets` may alias.
      count = targets.count
      targets.each { |rev| decide(manager, action, rev.revision_id) }
      count
    end

    def report_decisions(label, count)
      if count.positive?
        say "#{label} #{count} revision(s).", :green
      else
        say "No matching revisions found.", :yellow
      end
    end

    # Dispatch one revision decision to the review manager.
    #
    # @param manager [Review::ReviewManager]
    # @param action [Symbol] :accept or :reject
    # @param revision_id [String]
    # @return [Boolean, nil] outcome reported by the manager
    def decide(manager, action, revision_id)
      if action == :accept
        manager.accept(revision_id)
      else
        manager.reject(revision_id)
      end
    end

    # Filter revisions based on CLI options.
    #
    # @param manager [Review::ReviewManager] The review manager
    # @return [Array<Uniword::Revision>] Filtered revisions
    def filtered_revisions(manager)
      revisions = by_author(manager.list_revisions)
      revisions = filter_by_date_range(revisions, options[:since], options[:until])
      by_type(revisions)
    end

    def by_author(revisions)
      return revisions unless options[:author]

      revisions.select { |r| r.author == options[:author] }
    end

    def by_type(revisions)
      return revisions unless options[:type]

      revisions.select { |r| r.type == options[:type].to_sym }
    end

    # Keep revisions whose date falls within [since, until]. Dates are
    # ISO 8601; unparseable revision dates are dropped when a date
    # filter is active. Date-only bounds are interpreted as UTC days
    # (inclusive on both ends).
    #
    # @param revisions [Array<Uniword::Revision>]
    # @param since [String, nil] inclusive lower bound (ISO 8601)
    # @param until_date [String, nil] inclusive upper bound (ISO 8601)
    # @return [Array<Uniword::Revision>]
    def filter_by_date_range(revisions, since, until_date)
      lower = parse_filter_time(since)
      upper = parse_filter_time(until_date, end_of_day: true)
      return revisions unless lower || upper

      revisions.select { |revision| date_in_range?(revision.date, lower, upper) }
    end

    def date_in_range?(date_value, lower, upper)
      date = parse_filter_time(date_value)
      return false unless date

      (lower.nil? || date >= lower) && (upper.nil? || date <= upper)
    end

    # Parse an ISO 8601 timestamp or date (2026-01-31 or
    # 2026-01-31T12:00:00Z); nil when blank, exit 1 when unparseable.
    # Date-only values resolve to the start of the UTC day, or to the
    # last second of that day with end_of_day.
    #
    # @param value [String, nil]
    # @param end_of_day [Boolean] resolve date-only values to 23:59:59Z
    # @return [Time, nil]
    def parse_filter_time(value, end_of_day: false)
      return nil if value.nil? || value.to_s.empty?

      Time.iso8601(value.to_s)
    rescue ArgumentError
      start_of_day = start_of_filter_day(value)
      end_of_day ? start_of_day + 86_399 : start_of_day
    end

    # Start of the UTC day for a date-only value; exits on garbage.
    def start_of_filter_day(value)
      date = Date.iso8601(value.to_s)
      Time.utc(date.year, date.month, date.day)
    rescue ArgumentError
      say "Invalid date: '#{value}' (expected ISO 8601, " \
          "e.g. 2026-01-31 or 2026-01-31T12:00:00Z)", :red
      exit 1
    end

    # Format revision type for display.
    #
    # @param type [Symbol] The revision type
    # @return [String] Human-readable label
    def format_type(type)
      case type
      when :insert then "Insertion"
      when :delete then "Deletion"
      when :format_change then "Format change"
      else type.to_s
      end
    end

    # Save the document to the specified output path or overwrite.
    #
    # @param doc [Uniword::Wordprocessingml::DocumentRoot] The document
    # @param original_path [String] The original file path
    # @return [void]
    def save_output(doc, original_path)
      output_path = options[:output] || original_path
      doc.save(output_path)
    end

    def review_manager(path)
      Review::ReviewManager.new(load_document(path))
    end

    # Runs one whole-document decision, saves, and reports the count.
    def apply_to_all(path, verb, nothing_message)
      doc = load_document(path)
      count = yield Review::ReviewManager.new(doc)
      save_output(doc, path)

      if count.positive?
        say "#{verb} #{count} revision(s).", :green
      else
        say nothing_message, :yellow
      end
    end

    def toggle_track_changes(doc, state, target)
      if state == :on
        doc.track_changes_on!
      else
        doc.track_changes_off!
      end
      doc.save(target)
      say "Change tracking #{state.to_s.upcase} in #{target}", :green
    end

    def report_tracking_state(doc)
      say doc.track_changes_enabled? ? "ON" : "OFF"
    end

    def unknown_track_changes_command(command)
      say "Unknown subcommand: #{command}. Use on, off, or status.", :red
      exit 1
    end

    def interactive_session(doc)
      Review::InteractiveReview.new(Review::ReviewManager.new(doc),
                                    output: $stdout, input: $stdin)
    end

    # -- listing output --

    def print_comments_json(manager, comment_list)
      require "json"
      anchors = manager.comment_anchor_texts
      puts JSON.pretty_generate(comment_list.map { |comment| comment_json(comment, anchors) })
    end

    def comment_json(comment, anchors)
      {
        id: comment.comment_id,
        author: comment.author,
        date: comment.date,
        text: comment.text,
        anchored_text: anchors[comment.comment_id.to_s],
      }
    end

    def print_comments(comment_list)
      say "Comments (#{comment_list.count}):", :green
      comment_list.each_with_index { |comment, idx| print_comment(comment, idx) }
    end

    def print_comment(comment, idx)
      say "  #{idx + 1}. ID: #{comment.comment_id}"
      say "     Author: #{comment.author || '(unknown)'}"
      say "     Date:   #{comment.date || '(unknown)'}"
      say "     Text:   #{display_text(comment.text, 60)}"
    end

    def print_revisions_json(revisions)
      require "json"
      puts JSON.pretty_generate(revisions.map { |rev| revision_json(rev) })
    end

    def revision_json(rev)
      {
        id: rev.revision_id,
        author: rev.author,
        date: rev.date,
        type: rev.type.to_s,
        text: rev.text,
      }
    end

    def print_revisions(revisions)
      say "Tracked changes (#{revisions.count}):", :green
      revisions.each_with_index { |rev, idx| print_revision(rev, idx) }
    end

    def print_revision(rev, idx)
      say "  #{idx + 1}. ID: #{rev.revision_id}"
      say "     Type:   #{format_type(rev.type)}"
      say "     Author: #{rev.author || '(unknown)'}"
      say "     Date:   #{rev.date || '(unknown)'}"
      say "     Text:   #{display_text(rev.text, 40)}"
    end

    # Full text under --verbose, otherwise the first `limit` characters
    # with an ellipsis when the text was truncated.
    def display_text(text, limit)
      return text if options[:verbose]

      preview = text&.[](0..limit) || "(empty)"
      preview += "..." if text.to_s.length > limit
      preview
    end
  end
end
