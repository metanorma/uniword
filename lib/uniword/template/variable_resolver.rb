# frozen_string_literal: true

module Uniword
  module Template
    # Resolves variable expressions to values from data context.
    #
    # Handles nested property access (e.g., "chapter.number") and
    # conditional evaluation. Works with both Hash and object data sources.
    #
    # Responsibility: Variable resolution only
    # Single Responsibility Principle: Does NOT parse, render, or validate
    #
    # @example Resolve simple variable
    #   resolver = VariableResolver.new(title: "My Document")
    #   resolver.resolve("title") # => "My Document"
    #
    # @example Resolve nested property
    #   data = { chapter: { number: "5.1" } }
    #   resolver = VariableResolver.new(data)
    #   resolver.resolve("chapter.number") # => "5.1"
    #
    # @example Resolve from object
    #   class Chapter
    #     attr_reader :number
    #     def initialize(num)
    #       @number = num
    #     end
    #   end
    #   resolver = VariableResolver.new(Chapter.new("5.1"))
    #   resolver.resolve("number") # => "5.1"
    class VariableResolver
      COMPARISON_OPERATORS = {
        ">" => :>,
        "<" => :<,
        ">=" => :>=,
        "<=" => :<=,
      }.freeze

      NUMERIC_OPERATIONS = {
        :== => ->(left, right) { left == right },
        :!= => ->(left, right) { left != right },
        :> => ->(left, right) { left > right },
        :>= => ->(left, right) { left >= right },
        :< => ->(left, right) { left < right },
        :<= => ->(left, right) { left <= right },
        :+ => ->(left, right) { left + right },
        :- => ->(left, right) { left - right },
        :* => ->(left, right) { left * right },
        :/ => ->(left, right) { left / right },
      }.freeze
      Ractor.make_shareable(NUMERIC_OPERATIONS)

      LITERAL_VALUES = {
        "true" => true,
        "false" => false,
        "nil" => nil,
      }.freeze

      # Initialize resolver with data context
      #
      # @param data [Hash, Object] Data source for variable resolution
      # @param context [Hash] Additional context variables
      def initialize(data, context = {})
        @data = data
        @context = context
      end

      # Resolve variable expression to value
      #
      # Supports dot notation for nested properties:
      # - "title" => @data[:title] or @data.title
      # - "chapter.number" => @data[:chapter][:number] or @data.chapter.number
      #
      # @param expression [String] Variable expression (e.g., "title", "chapter.number")
      # @return [Object] Resolved value or nil if not found
      def resolve(expression)
        return nil if expression.nil? || expression.empty?

        parts = expression.to_s.split(".")

        # Start with root data
        value = @data

        # Navigate through each part
        parts.each do |part|
          break if value.nil?

          value = navigate_property(value, part)
        end

        value
      end

      # Evaluate conditional expression
      #
      # Supports:
      # - Simple truthiness: "has_annexes"
      # - Comparisons: "count > 5", "status == 'active'"
      #
      # @param condition [String] Condition expression
      # @return [Boolean] Evaluation result
      def evaluate(condition)
        return false if condition.nil? || condition.empty?
        return !!resolve(condition) if condition.match?(/^\w+(\.\w+)*$/)

        match = condition.match(/(.+?)\s*(>=|<=|==|!=|>|<)\s*(.+)/)
        return false unless match

        evaluate_match(match)
      end

      private

      def evaluate_match(match)
        evaluate_comparison(resolve(match[1].strip), match[2],
                            parse_literal(match[3].strip))
      end

      # Navigate to a property on an object
      #
      # Dispatches on the object's class: Hash keys, declared attributes
      # of Lutaml::Model objects, or public zero-arity readers on plain
      # Ruby objects.
      #
      # @param object [Object] Object to navigate
      # @param property [String] Property name
      # @return [Object] Property value or nil
      def navigate_property(object, property)
        case object
        when Hash
          object[property.to_sym] || object[property]
        when Lutaml::Model::Serializable
          read_model_attribute(object, property)
        else
          read_object_property(object, property)
        end
      end

      # Read a declared attribute from a Lutaml::Model object
      #
      # Only attributes declared in the model's schema are readable from
      # templates; arbitrary public methods are not exposed. The schema
      # acts as the allowlist, the model's public method table provides
      # the value.
      #
      # @param object [Lutaml::Model::Serializable] Model instance
      # @param property [String] Property name
      # @return [Object] Attribute value or nil when not declared
      def read_model_attribute(object, property)
        name = property.to_sym
        return unless object.class.attributes.key?(name)

        object.method(name).call
      end

      # Read a property from a plain Ruby object
      #
      # Looks the property up in the object's public method table.
      # Returns nil when the object has no such public method.
      #
      # @param object [Object] Object to read from
      # @param property [String] Property name
      # @return [Object] Property value or nil
      def read_object_property(object, property)
        object.method(property.to_sym).call
      rescue NameError
        nil
      end

      # Parse literal value from string
      #
      # @param value [String] Literal value string
      # @return [Object] Parsed value (number, string, etc.)
      def parse_literal(value)
        match = value.match(/^["'](.*)["']$/)
        return match[1] if match
        return LITERAL_VALUES[value] if LITERAL_VALUES.key?(value)
        return value.to_i if value.match?(/^\d+$/)
        return value.to_f if value.match?(/^\d+\.\d+$/)

        resolve(value) || value
      end

      # Evaluate comparison between two values
      #
      # @param left [Object] Left operand
      # @param operator [String] Comparison operator
      # @param right [Object] Right operand
      # @return [Boolean] Comparison result
      def evaluate_comparison(left, operator, right)
        return left == right if operator == "=="
        return left != right if operator == "!="

        symbol = COMPARISON_OPERATORS[operator]
        return false unless symbol

        compare_numerically(left, right, symbol)
      end

      # Compare values numerically
      #
      # @param left [Object] Left operand
      # @param right [Object] Right operand
      # @param operator [Symbol] Comparison operator
      # @return [Boolean] Comparison result
      def compare_numerically(left, right, operator)
        left_num = to_number(left)
        right_num = to_number(right)
        return false if left_num.nil? || right_num.nil?

        operation = NUMERIC_OPERATIONS[operator]
        raise ArgumentError, "Unsupported operator: #{operator.inspect}" unless operation

        operation.call(left_num, right_num)
      end

      # Convert value to number
      #
      # @param value [Object] Value to convert
      # @return [Numeric, nil] Numeric value or nil
      def to_number(value)
        return value if value.is_a?(Numeric)
        return value.to_i if value.to_s.match?(/^\d+$/)
        return value.to_f if value.to_s.match?(/^\d+\.\d+$/)

        nil
      end
    end
  end
end
