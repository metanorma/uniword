# frozen_string_literal: true

require "yaml"

module Uniword
  module Accessibility
    # Accessibility Checker - validate document accessibility compliance
    #
    # Responsibility: Orchestrate accessibility checking with profiles
    # Single Responsibility: Accessibility validation orchestration only
    #
    # External config: config/accessibility_profiles.yml
    #
    # @example Check document accessibility
    #   checker = AccessibilityChecker.new(profile: :wcag_2_1_aa)
    #   report = checker.check(document)
    #   puts report.summary
    #   report.export_html('accessibility_report.html')
    class AccessibilityChecker
      attr_reader :profile, :rules

      RULE_KEYS = %i[
        image_alt_text heading_structure table_headers list_structure
        reading_order color_usage contrast_ratio document_title
        descriptive_headings language_specification
      ].freeze

      # Initialize a new accessibility checker
      #
      # @param profile [Symbol] Profile name to use
      # @param config_file [String] Path to configuration file
      # @raise [ArgumentError] If profile not found
      def initialize(profile: :wcag_2_1_aa, config_file: nil)
        @profile_name = profile
        @config_file = config_file || default_config_path
        @config = load_config
        @profile = AccessibilityProfile.load(@config, @profile_name)
        @rules = initialize_rules
      end

      # Check document for accessibility compliance
      #
      # @param document [Document] Document to check
      # @return [AccessibilityReport] Detailed compliance report
      def check(document)
        report = AccessibilityReport.new(
          profile_name: @profile.name,
          profile_level: @profile.level,
        )
        run_rules(report, document)
        report
      end

      # Quick compliance check (boolean)
      #
      # @param document [Document] Document to check
      # @return [Boolean] True if compliant (no errors)
      def compliant?(document)
        check(document).compliant?
      end

      private

      # Load configuration from YAML file
      #
      # @return [Hash] Parsed configuration
      # @raise [Errno::ENOENT] If config file not found
      def load_config
        YAML.load_file(@config_file, symbolize_names: true)
      end

      # Get default configuration file path
      #
      # @return [String] Default config path
      def default_config_path
        File.expand_path("../../../config/accessibility_profiles.yml", __dir__)
      end

      # Initialize rules based on profile configuration
      #
      # @return [Array<AccessibilityRule>] Initialized rules
      def initialize_rules
        RULE_KEYS.filter_map do |key|
          rule_class_for(key).new(@profile.rule_config(key))
        end
      end

      def run_rules(report, document)
        @rules.each do |rule|
          next unless rule.enabled?

          rule.check(document).each { |v| report.add_violation(v) }
        end
      end

      def rule_class_for(key)
        class_name = "#{key.to_s.split('_').map(&:capitalize).join}Rule"
        Rules.const_get(class_name)
      end
    end
  end
end
