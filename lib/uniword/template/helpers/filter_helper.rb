# frozen_string_literal: true

module Uniword
  module Template
    module Helpers
      # Helper for applying filters to template values.
      #
      # Supports value transformations:
      # - format: Date/time formatting
      # - upcase: Uppercase text
      # - downcase: Lowercase text
      # - titleize: Title case text
      # - capitalize: Capitalize first letter
      # - currency: Format as currency
      #
      # Syntax: {{variable | filter}} or {{variable | filter: arg}}
      #
      # Responsibility: Filter application only
      # Single Responsibility Principle: Does NOT parse or render
      #
      # @example Apply filters
      #   helper = FilterHelper.new
      #   result = helper.apply("hello", "upcase") # => "HELLO"
      #   result = helper.apply(date, "format", "%Y-%m-%d")
      class FilterHelper
        SIMPLE_FILTERS = {
          "upcase" => :upcase,
          "downcase" => :downcase,
          "capitalize" => :capitalize,
          "strip" => :strip,
          "reverse" => :reverse,
        }.freeze

        # Apply filter to value
        #
        # @param value [Object] Value to filter
        # @param filter_name [String] Filter name
        # @param args [Array] Filter arguments
        # @return [Object] Filtered value
        def apply(value, filter_name, *args)
          name = filter_name.to_s
          case name
          when "format" then apply_format(value, format_argument(args))
          when "titleize" then titleize(value.to_s)
          when "currency" then apply_currency(value, currency_argument(args))
          when "number" then apply_number_format(value, args.first)
          when "truncate" then truncate(value.to_s, truncate_length(args))
          else apply_simple_filter(value, name)
          end
        end

        private

        def format_argument(args)
          args.first || "%Y-%m-%d"
        end

        def currency_argument(args)
          args.first || "USD"
        end

        def truncate_length(args)
          args.first&.to_i || 30
        end

        def apply_simple_filter(value, name)
          method_name = SIMPLE_FILTERS[name]
          return value unless method_name

          value.to_s.method(method_name).call
        end

        # Apply date/time formatting
        #
        # @param value [Object] Value to format
        # @param format_string [String] Format string
        # @return [String] Formatted value
        def apply_format(value, format_string)
          if value.is_a?(Date) || value.is_a?(Time)
            value.strftime(format_string)
          else
            value.to_s
          end
        rescue ArgumentError, TypeError => e
          Uniword.logger&.debug { "Filter 'format' failed: #{e.message}" }
          value.to_s
        end

        # Apply currency formatting
        #
        # @param value [Object] Numeric value
        # @param currency [String] Currency code
        # @return [String] Formatted currency
        def apply_currency(value, currency)
          num = value.to_f
          formatted = format("%.2f", num)
          "#{currency} #{formatted}"
        rescue ArgumentError, TypeError => e
          Uniword.logger&.debug { "Filter 'currency' failed: #{e.message}" }
          value.to_s
        end

        # Apply number formatting
        #
        # @param value [Object] Numeric value
        # @param precision [String, Integer] Decimal precision
        # @return [String] Formatted number
        def apply_number_format(value, precision)
          num = value.to_f
          prec = precision ? precision.to_i : 2
          format("%.#{prec}f", num)
        rescue ArgumentError, TypeError => e
          Uniword.logger&.debug { "Filter 'number' failed: #{e.message}" }
          value.to_s
        end

        # Convert to title case
        #
        # @param text [String] Text to convert
        # @return [String] Title case text
        def titleize(text)
          text.split(/\s+/).map(&:capitalize).join(" ")
        end

        # Truncate text to length
        #
        # @param text [String] Text to truncate
        # @param length [Integer] Maximum length
        # @return [String] Truncated text
        def truncate(text, length)
          return text if text.length <= length

          "#{text[0...length]}..."
        end
      end
    end
  end
end
