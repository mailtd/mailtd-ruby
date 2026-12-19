# frozen_string_literal: true

module MailTd
  # Shared request boundaries for resource clients. Keep path and query encoding separate.
  class Resource
    def initialize(transport)
      @http = transport
    end

    private

    def segment(value)
      text = value.to_s
      if text.strip.empty? || text == "." || text == ".."
        raise ArgumentError, "Expected a nonempty path segment"
      end

      URI.encode_www_form_component(text).gsub("+", "%20")
    end

    def rows(response, field)
      items = response[field]
      unless items.is_a?(Array) && items.all? { |item| item.is_a?(Hash) }
        raise ProtocolError, "Expected an array of objects in #{field}"
      end

      items
    end
  end
  private_constant :Resource
end
