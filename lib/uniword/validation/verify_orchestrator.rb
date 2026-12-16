# frozen_string_literal: true

require "time"

module Uniword
  module Validation
    # Orchestrates the three-layer DOCX verification process.
    #
    # Coordinates:
    # 1. OPC Package validation (ZIP, content types, relationships)
    # 2. XSD Schema validation (namespace-aware, via Moxml::XSD)
    # 3. Word Document semantic validation (extensible rule system)
    #
    # Returns a VerificationReport that can be serialized to JSON/YAML
    # or formatted for terminal output.
    #
    # @example Verify a DOCX file
    #   orchestrator = VerifyOrchestrator.new
    #   report = orchestrator.verify("document.docx")
    #   puts report.to_json
    #   puts TerminalFormatter.new.format(report)
    class VerifyOrchestrator
      # OPC issue codes that skip the downstream verification layers.
      CRITICAL_OPC_CODES = %w[OPC-001 OPC-004].freeze

      attr_reader :xsd_validation

      # Initialize the orchestrator.
      #
      # @param xsd_validation [Boolean] Enable XSD schema validation
      def initialize(xsd_validation: false)
        @xsd_validation = xsd_validation
      end

      # Verify a DOCX file.
      #
      # @param path [String] Path to .docx file
      # @return [Report::VerificationReport] Verification results
      def verify(path)
        start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        opc_layer = run_opc_layer(path)
        layers = [opc_layer] + downstream_layers(path, opc_layer)
        total_ms = elapsed_ms(start_time)
        Report::VerificationReport.new(file_path: path, valid: layers.all?(&:pass?),
                                       duration_ms: total_ms, layers: layers)
      end

      private

      def downstream_layers(path, opc_layer)
        return skipped_layers if critical_opc_failure?(opc_layer)

        [run_xsd_layer(path), run_semantic_layer(path)]
      end

      def critical_opc_failure?(opc_layer)
        opc_layer.issues.any? { |i| CRITICAL_OPC_CODES.include?(i.code) }
      end

      def skipped_layers
        [skipped_layer("XSD Schema"), skipped_layer("Word Document")]
      end

      def skipped_layer(name)
        Report::LayerResult.new(name: name, status: "skipped", duration_ms: 0,
                                issues: [])
      end

      def elapsed_ms(start_time)
        ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round
      end

      def run_opc_layer(path)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        issues = OpcValidator.new.validate(path)
        Report::LayerResult.new(
          name: "OPC Package",
          status: issues.any? { |i| i.severity == "error" } ? "fail" : "pass",
          duration_ms: elapsed_ms(start),
          issues: issues,
        )
      end

      def run_xsd_layer(path)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        config = @xsd_validation ? { "xml_schema" => { "xsd_validation" => true } } : {}
        result = Validators::XmlSchemaValidator.new(config).validate(path)
        layer_result("XSD Schema", result, start)
      end

      def run_semantic_layer(path)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        result = Validators::DocumentSemanticsValidator.new.validate(path)
        layer_result("Word Document", result, start)
      end

      def layer_result(name, result, start)
        Report::LayerResult.new(
          name: name,
          status: result.valid? ? "pass" : "fail",
          duration_ms: elapsed_ms(start),
          issues: extract_issues(result),
        )
      end

      def extract_issues(layer_result)
        convert_issues(layer_result.errors, "error") +
          convert_issues(layer_result.warnings, "warning") +
          convert_issues(layer_result.infos, "info")
      end

      def convert_issues(entries, severity)
        entries.map do |entry|
          Report::ValidationIssue.new(
            severity: severity,
            code: extract_code(entry[:message]),
            message: clean_message(entry[:message]),
          )
        end
      end

      def extract_code(message)
        match = message.match(/\[([A-Z]+-\d+)\]/)
        match ? match[1] : "UNK-000"
      end

      def clean_message(message)
        message.gsub(/\[[A-Z]+-\d+\]\s*/, "")
      end
    end
  end
end
