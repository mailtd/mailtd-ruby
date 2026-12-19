# frozen_string_literal: true

module MailTd
  class Error < StandardError; end

  # The server returned invalid JSON, an unexpected response shape or a broken event stream.
  class ProtocolError < Error; end

  # A non-success HTTP response or a terminal event on an established SSE connection.
  class APIError < Error
    attr_reader :status, :code, :request_id, :details, :retry_after

    def initialize(status:, payload:, request_id: nil, retry_after: nil, event: nil)
      @status = status
      @code = payload["error"] || payload["code"] || event || "http_#{status}"
      @request_id = payload["request_id"] || request_id
      @retry_after = retry_after
      @details = event ? payload : payload["details"]
      super(payload["message"] || "Mail.td request failed (HTTP #{status}, #{@code})")
    end
  end
end
