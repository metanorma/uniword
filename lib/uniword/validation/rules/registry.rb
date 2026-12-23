# frozen_string_literal: true

module Uniword
  module Validation
    module Rules
      # Registry for validation rules. Supports registration and lookup.
      #
      # Rules are registered globally and discovered by category or code.
      # Users can add custom rules by subclassing Base and calling register.
      #
      # @example Register a rule
      #   Rules.register(MyCustomRule)
      #
      # @example Get all rules
      #   Rules.all  # => [#<StyleReferencesRule>, #<FootnotesRule>, ...]
      #
      # @example Get rules by category
      #   Rules.for_category(:footnotes)  # => [#<FootnotesRule>]
      module Registry
        class << self
          # Register a validation rule class into the calling Ractor's
          # Context.
          #
          # @param rule_class [Class] A subclass of Base
          def register(rule_class)
            context = Uniword::Context.current
            context.lock.synchronize do
              rules = context.validation_rules
              rules << rule_class unless rules.include?(rule_class)
            end
            nil
          end

          # Get all registered rule instances.
          #
          # @return [Array<Base>]
          def all
            rule_classes.map(&:new)
          end

          # Get rule instances for a specific category.
          #
          # @param category [Symbol] Category name
          # @return [Array<Base>]
          def for_category(category)
            all.select { |r| r.category == category }
          end

          # Find a rule by its code.
          #
          # @param code [String] Rule code (e.g., "DOC-020")
          # @return [Base, nil]
          def find(code)
            all.find { |r| r.code == code }
          end

          # Clear the rules of the calling Ractor's Context (useful for
          # testing).
          def reset!
            Uniword::Context.current.validation_rules.clear
            nil
          end

          # Get all registered rule classes.
          #
          # @return [Array<Class>]
          def rule_classes
            Uniword::Context.current.validation_rules.dup
          end
        end
      end
    end
  end
end
