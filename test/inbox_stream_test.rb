# frozen_string_literal: true

require_relative "test_helper"

class InboxStreamTest < MailTdTest
  STREAM_HEADERS = { "Content-Type" => "text/event-stream; charset=utf-8" }.freeze

  def test_preserves_utf8_and_crlf_across_arbitrary_chunk_boundaries
    messages = []
    parser = MailTd.const_get(:InboxStream).new { |message| messages << message }
    frame = ": ping\r\n\r\nevent: message\r\ndata: {\"id\":\"m\",\r\ndata: \"subject\":\"你好\"}\r\n\r\n"
    frame.each_byte { |byte| parser.feed(byte.chr) }

    assert_equal [{ "id" => "m", "subject" => "你好" }], messages
  end

  def test_break_stops_iteration_before_the_next_message
    reply("data: {\"id\":\"m\"}\n\ndata: {\"id\":\"other\"}\n\n", headers: STREAM_HEADERS)
    first = @client.catch_all.stream_messages(domain: "private", inbox: "qa") do |message|
      break message.fetch("id")
    end

    assert_equal "m", first
    assert_equal "text/event-stream", received("GET", "/domains/private/stream/qa").headers["accept"]
  end

  def test_terminal_events_are_not_mail
    events = {
      "error" => { error: "slow_consumer" },
      "quota_exceeded" => {},
      "reconnect" => { retry_ms: 1000 }
    }
    events.each do |event, data|
      reply("event: #{event}\ndata: #{JSON.generate(data)}\n\n", headers: STREAM_HEADERS)
      error = assert_raises(MailTd::APIError) do
        @client.catch_all.stream_messages(domain: "private") { flunk "Unexpected message" }
      end
      assert_equal data.fetch(:error, event), error.code
      assert_equal 200, error.status
      assert_equal 1000, error.details.fetch("retry_ms") if event == "reconnect"
    end
  end

  def test_partial_frame_does_not_yield_a_message_on_disconnect
    reply("data: {\"id\":\"truncated\"}\n", headers: STREAM_HEADERS)
    assert_raises(EOFError) do
      @client.catch_all.stream_messages(domain: "private") { flunk "Unexpected partial message" }
    end
  end

  def test_frame_size_limit_applies_before_a_newline_arrives
    reply("data: " + ("x" * 65_536), headers: STREAM_HEADERS)
    assert_raises(MailTd::ProtocolError) do
      @client.catch_all.stream_messages(domain: "private") { flunk "Unexpected oversized message" }
    end
  end
end
