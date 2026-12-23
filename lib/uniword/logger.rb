# frozen_string_literal: true

require "logger"

module Uniword
  # Simple logger wrapper for Uniword
  # Provides consistent logging across the library
  #
  # @example
  #   Uniword::Logger.info("Processing document")
  #   Uniword::Logger.warn("Deprecation warning")
  #   Uniword::Logger.error("Failed to process")
  module Logger
    class << self
      # The logger of the calling Ractor's Context: a logger cannot cross
      # a Ractor boundary, so each Ractor logs through its own.
      #
      # @return [::Logger] The logger instance
      def logger
        Context.current.logger ||= create_default_logger
      end

      # Set the logger of the calling Ractor's Context.
      #
      # @param custom_logger [::Logger] Custom logger instance
      # @return [::Logger] The logger that was set
      def logger=(custom_logger)
        Context.current.logger = custom_logger
      end

      # Log an info message
      #
      # @param message [String] The message to log
      # @return [void]
      def info(message)
        logger.info(message)
      end

      # Log a warning message
      #
      # @param message [String] The message to log
      # @return [void]
      def warn(message)
        logger.warn(message)
      end

      # Log an error message
      #
      # @param message [String] The message to log
      # @return [void]
      def error(message)
        logger.error(message)
      end

      # Log a debug message
      #
      # @param message [String] The message to log
      # @return [void]
      def debug(message)
        logger.debug(message)
      end

      # Create the default logger instance a Context builds its logger
      # from.
      #
      # @return [::Logger] New logger instance
      def create_default_logger
        log = ::Logger.new($stdout)
        log.level = ::Logger::WARN
        log.formatter = proc do |severity, _datetime, _progname, msg|
          "[Uniword] #{severity}: #{msg}\n"
        end
        log
      end
    end
  end
end
