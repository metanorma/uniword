# frozen_string_literal: true

require "net/http"
require "uri"
# LinkChecker autoloaded via lib/uniword/validation.rb

module Uniword
  module Validation
    module Checkers
      # Validates external HTTP/HTTPS links.
      #
      # Responsibility: Validate external URLs are accessible.
      # Single Responsibility: External link validation only.
      #
      # Performs HTTP requests to verify:
      # - URL is accessible
      # - Response status is acceptable
      # - Follows redirects if configured
      #
      # Configuration options:
      # - timeout: Request timeout in seconds
      # - retry_count: Number of retries on failure
      # - retry_delay: Delay between retries in seconds
      # - allowed_status_codes: HTTP status codes considered valid
      # - follow_redirects: Whether to follow redirects
      # - max_redirects: Maximum number of redirects to follow
      # - check_ssl: Whether to verify SSL certificates
      # - user_agent: User agent string for requests
      #
      # @example Create and use checker
      #   checker = ExternalLinkChecker.new(config: {
      #     timeout: 10,
      #     retry_count: 3
      #   })
      #   result = checker.check(hyperlink)
      class ExternalLinkChecker < LinkChecker
        # Default configuration values
        DEFAULTS = {
          timeout: 10,
          retry_count: 3,
          retry_delay: 1,
          allowed_status_codes: [200, 201, 301, 302, 303, 307, 308],
          follow_redirects: true,
          max_redirects: 5,
          check_ssl: true,
          user_agent: "Uniword Link Validator/1.0",
        }.freeze
        Ractor.make_shareable(DEFAULTS)

        # Check if this checker can validate the given link.
        #
        # @param link [Object] The link to check
        # @return [Boolean] true if link has an HTTP/HTTPS URL
        #
        # @example
        #   checker.can_check?(hyperlink) # => true
        def can_check?(link)
          return false unless enabled?
          return false unless link.is_a?(Lutaml::Model::Serializable) && link.class.attributes.key?(:url)

          url = link.url
          url&.to_s&.match?(%r{^https?://})
        end

        # Validate the external link.
        #
        # @param link [Object] The link to validate
        # @param document [Object] The document (unused for external links)
        # @return [ValidationResult] The validation result
        #
        # @example
        #   result = checker.check(hyperlink)
        def check(link, _document = nil)
          return ValidationResult.unknown(link, "Checker disabled") unless enabled?

          url = link.url
          retry_count = config_value(:retry_count, DEFAULTS[:retry_count])
          perform_with_retries(url, link, retry_count)
        end

        private

        def perform_with_retries(url, link, retry_count)
          last_error = nil
          (retry_count + 1).times do |attempt|
            return perform_check(url, link)
          rescue StandardError => e
            last_error = e
            sleep_retry_delay if attempt < retry_count
          end

          connection_failure(link, retry_count, last_error)
        end

        def sleep_retry_delay
          sleep(config_value(:retry_delay, DEFAULTS[:retry_delay]))
        end

        def connection_failure(link, retry_count, last_error)
          ValidationResult.failure(
            link,
            "Failed to connect after #{retry_count + 1} attempts: " \
            "#{last_error.message}",
            metadata: { error: last_error.class.name },
          )
        end

        # Perform the actual HTTP check.
        #
        # @param url_string [String] The URL to check
        # @param link [Object] The link object
        # @return [ValidationResult] The validation result
        def perform_check(url_string, link)
          follow_check(URI.parse(url_string), link)
        rescue StandardError => e
          error_result(link, e)
        end

        def follow_check(uri, link)
          redirects_followed = 0
          loop do
            response = make_request(uri)
            result, next_uri = response_step(link, response, redirects_followed)
            return result if result

            redirects_followed += 1
            uri = next_uri
          end
        end

        def response_step(link, response, redirects_followed)
          status_code = response.code.to_i
          failure = status_failure(link, response, status_code)
          return [failure, nil] if failure

          if redirect?(status_code)
            redirect_result = redirect_outcome(link, response, status_code,
                                               redirects_followed + 1)
            return [redirect_result, nil] if redirect_result

            return [nil, URI.parse(response["location"])]
          end

          [success_result(link, status_code, redirects_followed), nil]
        end

        def status_failure(link, response, status_code)
          allowed = config_value(:allowed_status_codes,
                                 DEFAULTS[:allowed_status_codes])
          return if allowed.include?(status_code)

          ValidationResult.failure(
            link,
            "HTTP #{status_code}: #{response.message}",
            metadata: { status_code: status_code },
          )
        end

        def redirect_outcome(link, response, status_code, redirects_followed)
          max_redirects = config_value(:max_redirects, DEFAULTS[:max_redirects])
          if redirects_followed > max_redirects
            return too_many_redirects_result(link, redirects_followed)
          end
          return nil if follow_redirects?

          redirect_warning_result(link, response, status_code)
        end

        def too_many_redirects_result(link, redirects_followed)
          ValidationResult.failure(
            link,
            "Too many redirects (#{redirects_followed})",
            metadata: { redirects: redirects_followed },
          )
        end

        def follow_redirects?
          config_value(:follow_redirects, DEFAULTS[:follow_redirects])
        end

        def redirect_warning_result(link, response, status_code)
          ValidationResult.warning(
            link,
            "Redirect detected: #{status_code} to #{response['location']}",
            metadata: { status_code: status_code,
                        location: response["location"] },
          )
        end

        def success_result(link, status_code, redirects_followed)
          metadata = { status_code: status_code }
          metadata[:redirects] = redirects_followed if redirects_followed.positive?
          ValidationResult.success(link, metadata: metadata)
        end

        def error_result(link, error)
          case error
          when URI::InvalidURIError then invalid_url_result(link, error)
          when SocketError then host_not_found_result(link, error)
          when Timeout::Error then ValidationResult.failure(link, "Request timeout")
          else connection_error_result(link, error)
          end
        end

        def invalid_url_result(link, error)
          ValidationResult.failure(link, "Invalid URL: #{error.message}")
        end

        def host_not_found_result(link, error)
          ValidationResult.failure(link, "Host not found: #{error.message}")
        end

        def connection_error_result(link, error)
          ValidationResult.failure(
            link,
            "Connection error: #{error.message}",
            metadata: { error: error.class.name },
          )
        end

        # Make HTTP request.
        #
        # @param uri [URI] The URI to request
        # @return [Net::HTTPResponse] The response
        def make_request(uri)
          timeout = config_value(:timeout, DEFAULTS[:timeout])
          user_agent = config_value(:user_agent, DEFAULTS[:user_agent])
          Net::HTTP.start(uri.host, uri.port, **http_options(uri, timeout)) do |http|
            http.request(head_request(uri, user_agent))
          end
        end

        def http_options(uri, timeout)
          check_ssl = config_value(:check_ssl, DEFAULTS[:check_ssl])
          {
            use_ssl: uri.scheme == "https",
            verify_mode: check_ssl ? OpenSSL::SSL::VERIFY_PEER : OpenSSL::SSL::VERIFY_NONE,
            open_timeout: timeout,
            read_timeout: timeout,
          }
        end

        def head_request(uri, user_agent)
          request = Net::HTTP::Head.new(uri.request_uri)
          request["User-Agent"] = user_agent
          request
        end

        # Check if status code is a redirect.
        #
        # @param status_code [Integer] HTTP status code
        # @return [Boolean] true if redirect
        def redirect?(status_code)
          [301, 302, 303, 307, 308].include?(status_code)
        end
      end
    end
  end
end
