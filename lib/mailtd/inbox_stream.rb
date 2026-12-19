# frozen_string_literal: true

module MailTd
  # Net::HTTP chunks can split a UTF-8 codepoint, a CRLF pair or a JSON field.
  # Keep a single bounded frame in bytes and decode it only at the blank line.
  class InboxStream
    MAX_FRAME_BYTES = 64 * 1024

    def initialize(&on_message)
      @on_message = on_message
      @frame = String.new(encoding: Encoding::BINARY)
      @line_start = 0
    end

    def feed(chunk)
      chunk.b.each_line("\n") do |part|
        raise ProtocolError, "SSE frame exceeds 64 KiB" if @frame.bytesize + part.bytesize > MAX_FRAME_BYTES

        @frame << part
        next unless part.end_with?("\n")

        length = @frame.bytesize - @line_start
        if length == 1 || (length == 2 && @frame.end_with?("\r\n"))
          dispatch
          @frame.clear
        end
        @line_start = @frame.bytesize
      end
    end

    private

    def dispatch
      event = "message"
      data = []
      @frame.each_line(chomp: true) do |line|
        field, _, value = line.partition(":")
        case field
        when "event" then event = value.strip
        when "data" then data << value.delete_prefix(" ")
        end
      end
      return if data.empty?

      case event
      when "message"
        message = decode(data)
        unless message["id"].is_a?(String) && !message["id"].empty?
          raise ProtocolError, "Missing SSE message ID"
        end

        @on_message.call(message)
      when "error", "quota_exceeded", "reconnect"
        raise APIError.new(status: 200, event:, payload: decode(data))
      end
    end

    def decode(lines)
      data = JSON.parse(lines.join("\n").force_encoding(Encoding::UTF_8))
      raise ProtocolError, "Expected an SSE JSON object" unless data.is_a?(Hash)

      data
    rescue JSON::ParserError
      raise ProtocolError, "Invalid SSE JSON", cause: nil
    end
  end
  private_constant :InboxStream
end
