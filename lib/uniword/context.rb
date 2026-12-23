# frozen_string_literal: true

module Uniword
  # What the code using uniword runs with in one Ractor: its policy (the
  # Configuration), its logger, its lock and its registries. The caller
  # creates one per Ractor and hands it exactly what it wants there; a
  # Ractor boundary copies whatever is passed in, so the worker owns its
  # own. What every Ractor shares is the global read-only content only:
  # the frozen constants (built-in part definitions, lookup tables,
  # patterns) a new Context seeds its registries from.
  #
  #   # in the main Ractor
  #   Uniword.configure { |config| config.xsd_validation = true }
  #   configuration = Uniword.configuration
  #   registries = Uniword::Context.current.registries
  #
  #   # per worker: both cross the boundary as the worker's own copies
  #   worker = Ractor.new(configuration, registries) do |config, regs|
  #     Uniword::Context.current = Uniword::Context.new(
  #       configuration: config, registries: regs
  #     )
  #     ...
  #   end
  #
  # A Ractor without a bound Context gets one with the default policy and
  # the built-in registrations.
  class Context
    CONTEXT_KEY = :__uniword_context__

    REGISTRIES = %i[part_loaders element_classes validation_rules
                    plugin_validators plugin_transformers plugin_cli_commands
                    ooxml_part_definitions redact_patterns
                    lint_rule_types].freeze

    attr_accessor :logger
    attr_reader :configuration, :lock, :part_loaders, :element_classes,
                :validation_rules, :plugin_validators, :plugin_transformers,
                :plugin_cli_commands, :ooxml_part_definitions,
                :redact_patterns, :lint_rule_types

    # @param logger [::Logger, nil] the logger; built on first use when nil
    # @param configuration [Configuration] the policy of this Ractor
    # @param registries [Hash, nil] registrations to carry over (as
    #   #registries produced them); the built-ins seed what is left out
    def initialize(logger: nil, configuration: Configuration.new,
                   registries: nil)
      @logger = logger
      @configuration = configuration
      @lock = Mutex.new
      @part_loaders, @element_classes, @validation_rules,
        @plugin_validators, @plugin_transformers, @plugin_cli_commands,
        @ooxml_part_definitions, @redact_patterns, @lint_rule_types =
        REGISTRIES.map { |key| seeded(registries, key) }
      @plurimath_available = nil
    end

    # Whether Plurimath is loadable here; asked once per Context.
    def plurimath_available?
      @plurimath_available ||= begin
        require "plurimath"
        true
      rescue LoadError
        false
      end
    end

    # The registrations of this Context, for a worker Ractor's Context.
    def registries
      REGISTRIES.to_h { |key| [key, public_send(key)] }
    end

    class << self
      # The Context of the calling Ractor: the one bound with #current=,
      # or a default one built on first use and bound from then on.
      def current
        Ractor.current[CONTEXT_KEY] ||= new
      end

      # Binds +context+ to the calling Ractor.
      def current=(context)
        Ractor.current[CONTEXT_KEY] = context
      end
    end

    private

    # The handed-over registry under +key+, or the built-in seed.
    def seeded(registries, key)
      (registries || {}).fetch(key) { default_registry(key) }
    end

    def default_registry(key)
      case key
      when :part_loaders
        Docx::PartLoader::BUILT_INS.dup
      when :ooxml_part_definitions
        Ooxml::PartRegistry::BUILT_INS.map do |attrs|
          Ooxml::PartDefinition.new(**attrs)
        end
      when :validation_rules, :redact_patterns then []
      else {}
      end
    end
  end
end
