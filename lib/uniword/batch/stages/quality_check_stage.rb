# frozen_string_literal: true

module Uniword
  module Batch
    # Processing stage that runs quality checks on documents.
    #
    # Responsibility: Run document quality checker with configured rules.
    # Single Responsibility - only handles quality checking.
    #
    # @example Use in pipeline
    #   stage = QualityCheckStage.new(
    #     rules_file: 'config/quality_rules.yml',
    #     fail_on_errors: false
    #   )
    #   document = stage.process(document, context)
    class QualityCheckStage < ProcessingStage
      # Initialize quality check stage
      #
      # @param options [Hash] Stage options
      # @option options [String] :rules_file Path to quality rules configuration
      # @option options [Boolean] :fail_on_errors Raise error if quality errors found
      # @option options [Boolean] :fail_on_warnings Raise error if warnings found
      # @option options [Boolean] :generate_report Generate quality report file
      def initialize(options = {})
        super
        @rules_file = options[:rules_file]
        @fail_on_errors = options.fetch(:fail_on_errors, false)
        @fail_on_warnings = options.fetch(:fail_on_warnings, false)
        @generate_report = options.fetch(:generate_report, true)

        # Initialize quality checker
        @checker = initialize_checker
      end

      # Process document to run quality checks
      #
      # @param document [Document] Document to process
      # @param context [Hash] Processing context
      # @return [Document] Processed document
      # @raise [QualityCheckError] if quality checks fail and fail_on_errors is true
      def process(document, context = {})
        log "Running quality checks on #{context[:filename]}"
        report = @checker.check(document)
        log_report_summary(report)
        generate_report_file(report, context) if @generate_report && context[:output_path]
        check_failure_conditions(report, context[:filename])
        document
      end

      # Get stage description
      #
      # @return [String] Description
      def description
        "Run quality checks"
      end

      private

      # Initialize quality checker
      #
      # @return [Quality::DocumentChecker] Checker instance
      def initialize_checker
        if @rules_file
          Quality::DocumentChecker.new(rules_file: @rules_file)
        else
          Quality::DocumentChecker.new
        end
      rescue Quality::QualityCheckError => e
        log "Failed to initialize quality checker: #{e.message}", level: :error
        # Return checker with default config
        Quality::DocumentChecker.new
      end

      # Log report summary
      #
      # @param report [Quality::QualityReport] Quality report
      def log_report_summary(report)
        if report.valid?
          log "Quality check passed - no violations found"
        else
          log_violation_summary(report)
        end
      end

      def log_violation_summary(report)
        log "Quality check found violations:", level: :warn
        log_violation_count("Errors", report.errors.size)
        log_violation_count("Warnings", report.warnings.size)
        log_violation_count("Info", report.infos.size, level: :info)
        log_first_violations(report.violations)
        log_remaining_violations(report.violations.size)
      end

      def log_violation_count(label, count, level: :warn)
        return unless count.positive?

        log "  #{label}: #{count}", level: level
      end

      def log_first_violations(violations)
        violations.first(5).each do |violation|
          level = violation.error? ? :error : :warn
          log "  [#{violation.severity.upcase}] #{violation.rule}: #{violation.message}",
              level: level
        end
      end

      def log_remaining_violations(total)
        return unless total > 5

        log "  ... and #{total - 5} more violation(s)"
      end

      # Generate quality report file
      #
      # @param report [Quality::QualityReport] Quality report
      # @param context [Hash] Processing context
      def generate_report_file(report, context)
        output_dir = File.dirname(context[:output_path])
        filename = File.basename(context[:input_path], ".*")
        report_path = File.join(output_dir, "#{filename}_quality_report.json")

        begin
          File.write(report_path, report.to_json)
          log "Quality report saved to #{report_path}"
        rescue StandardError => e
          log "Failed to save quality report: #{e.message}", level: :warn
        end
      end

      # Check failure conditions and raise if needed
      #
      # @param report [Quality::QualityReport] Quality report
      # @param filename [String] Filename for error message
      # @raise [QualityCheckError] if conditions met
      def check_failure_conditions(report, filename)
        if @fail_on_errors && report.has_errors?
          raise Quality::QualityCheckError,
                "Quality check failed for #{filename}: " \
                "#{report.errors.size} error(s) found"
        end

        return unless @fail_on_warnings && report.has_warnings?

        raise Quality::QualityCheckError,
              "Quality check failed for #{filename}: " \
              "#{report.warnings.size} warning(s) found"
      end
    end
  end
end
