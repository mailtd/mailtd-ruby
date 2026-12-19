# frozen_string_literal: true

module MailTd
  class Transport
    GUEST = Object.new.freeze
    MAX_RETRY_DELAY = 30
    RETRYABLE_STATUSES = [429, 503].freeze
    METHODS = {
      post: Net::HTTP::Post, put: Net::HTTP::Put, patch: Net::HTTP::Patch, delete: Net::HTTP::Delete
    }.freeze

    attr_reader :timeout

    def self.valid_token?(token)
      token.is_a?(String) && token.match?(/\A[!-~]+\z/)
    end

    def initialize(token:, base_url:, timeout:, max_retries:)
      @guest = GUEST.equal?(token)
      unless guest? || Transport.valid_token?(token)
        raise ArgumentError, "Supply the API token without the Bearer prefix"
      end
      unless max_retries.is_a?(Integer) && max_retries.between?(0, 10)
        raise ArgumentError, "max_retries must be between 0 and 10"
      end

      @timeout = Float(timeout)
      raise ArgumentError, "Expected a positive timeout" unless @timeout.finite? && @timeout.positive?

      @uri = normalize_url(base_url)
      @max_retries = max_retries
      @api_token = !guest? && token.start_with?("td_", "tm_pro_")
      @headers = { "User-Agent" => "mailtd-ruby/#{VERSION}" }
      @headers["Authorization"] = "Bearer #{token}" unless guest?
      @headers.freeze
    end

    def inspect
      "#<#{self.class} #{@uri}>"
    end

    def api_token?
      @api_token
    end

    def guest?
      @guest
    end

    def get(path, params: {}, accept: "application/json", timeout: @timeout, retries: true)
      params = params.compact
      # A GET with delete schedules a write even if the caller never receives the response.
      replay = retries && !params.key?(:delete) && !params.key?("delete")
      attempts = 0
      begin
        request = Net::HTTP::Get.new(target(path, params), @headers)
        request["Accept"] = accept
        request["Accept-Encoding"] = "identity" unless accept == "application/json"
        response = perform(request, timeout)
        return json_object(response.body) if accept == "application/json"

        raise ProtocolError, "Missing response body" unless response.body

        encoding = accept.start_with?("text/") ? Encoding::UTF_8 : Encoding::BINARY
        response.body.force_encoding(encoding)
      rescue APIError => e
        raise unless replay && RETRYABLE_STATUSES.include?(e.status) && attempts < @max_retries

        delay = e.retry_after || [0.5 * (2**attempts), MAX_RETRY_DELAY].min
        raise if delay > MAX_RETRY_DELAY

        attempts += 1
        sleep(delay)
        retry
      end
    end

    def write(method, path, body = nil, params: {}, raw: false, with_status: false)
      request = METHODS.fetch(method).new(target(path, params), @headers)
      request["Accept"] = "application/json"
      if raw
        request.content_type = "message/rfc822"
        request.body = body
      elsif !body.nil?
        request.content_type = "application/json"
        request.body = JSON.generate(body)
      end

      response = perform(request, @timeout)
      data = json_object(response.body) unless response.code == "204"
      with_status ? [response.code.to_i, data] : data
    end

    def stream(path, &on_chunk)
      request = Net::HTTP::Get.new(target(path, {}), @headers)
      request["Accept"] = "text/event-stream"
      request["Accept-Encoding"] = "identity"
      perform(request, @timeout) do |response|
        raise ProtocolError, "Expected text/event-stream" unless response.content_type == "text/event-stream"

        response.read_body(&on_chunk)
      end
      raise EOFError, "Mail.td closed the event stream"
    end

    private

    def normalize_url(url)
      uri = URI.parse(url.to_s.strip)
      unless uri.is_a?(URI::HTTP) && uri.hostname && !uri.userinfo && !uri.query && !uri.fragment
        raise ArgumentError, "Expected an HTTP(S) URL without credentials, query or fragment"
      end

      prefix = uri.path.sub(%r{/+\z}, "").sub(%r{(?:/api/v2)+\z}, "/api/v2")
      unless prefix.end_with?("/api/v2")
        prefix += prefix.end_with?("/api") ? "/v2" : "/api/v2"
      end
      uri.path = prefix
      uri.freeze
    rescue URI::InvalidURIError
      raise ArgumentError, "Invalid base URL", cause: nil
    end

    def target(path, params)
      url = @uri.path + path
      params.empty? ? url : "#{url}?#{URI.encode_www_form(params)}"
    end

    def perform(request, timeout)
      http = Net::HTTP.new(@uri.hostname, @uri.port)
      http.use_ssl = @uri.scheme == "https"
      http.open_timeout = [timeout, 10].min
      http.read_timeout = http.write_timeout = timeout
      http.ignore_eof = false
      http.max_retries = 0 # Only the explicit read policy above may replay a request.

      http.start do |connection|
        connection.request(request) do |response|
          raise response_error(response) unless response.is_a?(Net::HTTPSuccess)

          yield response if block_given?
        end
      end
    end

    def json_object(body)
      data = JSON.parse(body.to_s)
      raise ProtocolError, "Expected a JSON object" unless data.is_a?(Hash)

      data
    rescue JSON::ParserError
      raise ProtocolError, "Invalid JSON in Mail.td response", cause: nil
    end

    def response_error(response)
      # Edge proxies can return HTML. Preserve the status and request ID without echoing the page.
      payload = begin
        json_object(response.body)
      rescue ProtocolError
        {}
      end
      APIError.new(status: response.code.to_i, payload:, request_id: response["X-Request-Id"],
                   retry_after: retry_delay(response))
    end

    def retry_delay(response)
      value = response["Retry-After"] || response["RateLimit-Reset"]
      return unless value
      return value.to_i if value.match?(/\A\d+\z/)

      [Time.httpdate(value) - Time.now, 0].max
    rescue ArgumentError
      nil # Invalid delay hints use the normal bounded backoff.
    end
  end
  private_constant :Transport
end
