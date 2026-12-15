# frozen_string_literal: true

require "rainbow"

module Uniword
  module Validation
    module Report
      # Formats a VerificationReport as rich terminal output using Rainbow.
      class TerminalFormatter
        LAYER_WIDTH = 48

        # Format a report for terminal display.
        #
        # @param report [VerificationReport] The report to format
        # @param verbose [Boolean] Show detailed issue listing
        # @return [String] Formatted terminal output
        def format(report, verbose: false)
          lines = header_lines(report)
          report.layers.each { |layer| append_layer_lines(lines, layer, verbose) }
          lines << ""
          lines << Rainbow("\xE2\x94\x80" * 52).color("#555555")
          lines << format_summary(report)
          lines << ""
          lines.join("\n")
        end

        private

        def header_lines(report)
          ["", Rainbow("  \xF0\x9F\x94\x8D  Verifying: #{report.file_path}").bright, ""]
        end

        def append_layer_lines(lines, layer, verbose)
          lines << format_layer(layer)
          if verbose || layer.fail?
            layer.issues.each { |issue| lines << format_issue(issue) }
          elsif layer.warnings.any?
            layer.warnings.each { |issue| lines << format_issue(issue) }
          end
        end

        def format_layer(layer)
          name_display = Rainbow(layer.name).bright
          fill = "\xE2\x94\x81" * [LAYER_WIDTH - layer.name.length - 2, 3].max
          "#{name_display} #{Rainbow(fill).color('#444444')} " \
            "#{layer_status_icon(layer)}#{format_timing(layer.duration_ms)}"
        end

        def layer_status_icon(layer)
          if layer.pass?
            Rainbow(" \xE2\x9C\x85 ").green
          else
            Rainbow(" \xE2\x9D\x8C ").red
          end
        end

        def format_timing(duration_ms)
          Rainbow("(#{duration_ms}ms)").color("#888888")
        end

        def format_issue(issue)
          parts = [format_issue_header(issue)]
          parts << format_part_line(issue) if issue.part
          parts << "" << "   #{issue.message}"
          parts << format_suggestion_line(issue) if issue.suggestion
          parts.join("\n")
        end

        def format_issue_header(issue)
          "#{severity_icon(issue.severity)}  #{Rainbow(issue.code).bright}"
        end

        def format_part_line(issue)
          Rainbow("  #{issue.part}#{line_suffix(issue)}").color("#888888")
        end

        def format_suggestion_line(issue)
          "   #{Rainbow("\xF0\x9F\x92\xA1").bright} " \
            "#{Rainbow(issue.suggestion).italic}"
        end

        def format_summary(report)
          errors = report.all_errors.count
          warnings = report.all_warnings.count

          parts = summary_prefix(report.layers.count)
          parts.concat(summary_status_parts(errors, warnings))
          parts << format_summary_timing(report.duration_ms)
          parts.join("  ")
        end

        def summary_status_parts(errors, warnings)
          parts = []
          parts << error_summary(errors) if errors.positive?
          parts << warning_summary(warnings) if warnings.positive?
          parts << passed_summary if errors.zero? && warnings.zero?
          parts
        end

        def format_summary_timing(duration_ms)
          Rainbow(" \xE2\x8F\xB1 #{duration_ms}ms").color("#888888").to_s
        end

        def summary_prefix(layers_count)
          [Rainbow("  \xF0\x9F\x93\x8A").bright.to_s,
           "  #{layers_count} layers",
           Rainbow("\xC2\xB7").color("#555555").to_s]
        end

        def error_summary(count)
          Rainbow(" \xE2\x9D\x8C #{count} error#{plural_suffix(count)}").red.to_s
        end

        def warning_summary(count)
          Rainbow(" \xE2\x9A\xA0\xEF\xB8\x8F #{count} warning#{plural_suffix(count)}").yellow.to_s
        end

        def passed_summary
          Rainbow(" \xE2\x9C\x85 All checks passed").green.to_s
        end

        def plural_suffix(count)
          count == 1 ? "" : "s"
        end

        def severity_icon(severity)
          case severity
          when "error"   then Rainbow("\xE2\x9D\x8C").red
          when "warning" then Rainbow("\xE2\x9A\xA0\xEF\xB8\x8F").yellow
          when "info"    then Rainbow("\xE2\x84\xB9\xEF\xB8\x8F").blue
          when "notice"  then Rainbow("\xF0\x9F\x92\xA1").cyan
          else Rainbow("\xE2\x80\xA2")
          end
        end

        def line_suffix(issue)
          issue.line ? ":#{issue.line}" : ""
        end
      end
    end
  end
end
