# frozen_string_literal: true

require_relative "test_helper"

class TransportTest < MailTdTest
  def test_credentials_are_redacted_and_base_path_is_normalized
    client = MailTd::Client.new(token: "td_test", base_url: "#{@base_url}/api/v2/api/v2/")
    refute_includes client.inspect, "td_test"
    reply({ domains: [] })
    client.mailboxes.list_system_domains
    received("GET", "/system-domains")
    assert_raises(ArgumentError) { MailTd::Client.new(token: "Bearer token") }
    assert_raises(ArgumentError) { MailTd::Client.new(token: "a", base_url: "https://user@mx.test") }
    assert_raises(ArgumentError) { client.mailboxes.get("..") }
  end

  def test_rate_limit_retries_are_bounded
    client = MailTd::Client.new(token: "td_test", base_url: @base_url, max_retries: 1)
    reply(status: 503, headers: { "RateLimit-Reset" => "0" })
    reply({ error: "rate_limited", message: "Try later" }, status: 429, headers: { "Retry-After" => "0" })
    error = assert_raises(MailTd::APIError) { client.mailboxes.me }
    assert_equal 429, error.status
    assert_equal "rate_limited", error.code
    assert_equal "req-1", error.request_id
    assert_equal 0, error.retry_after
    assert_equal 2, @requests.size
  end

  def test_long_delays_and_non_json_errors_preserve_http_status
    reply("<html>Busy</html>", status: 503, headers: { "Retry-After" => "120" })
    error = assert_raises(MailTd::APIError) { @client.mailboxes.me }
    assert_equal 120, error.retry_after
    assert_equal "http_503", error.code
    assert_equal 1, @requests.size
    refute_includes error.message, "<html>"
  end

  def test_mutations_and_reads_with_deletion_are_never_retried
    3.times { reply(status: 503, headers: { "Retry-After" => "0" }) }

    assert_raises(MailTd::APIError) { @client.mailboxes.create(address: "qa@mx.test", password: "test") }
    assert_raises(MailTd::APIError) do
      @client.catch_all.message(domain: "private", id: "m").read_and_delete
    end
    assert_raises(MailTd::APIError) do
      @client.catch_all.list_messages(domain: "private", delete_after: "10s")
    end
    received("POST", "/accounts")
    received("GET", "/domains/private/messages/m?delete=0s")
    received("GET", "/domains/private/inboxes/*?delete=10s")
    assert_empty @requests
  end

  def test_network_disconnect_does_not_replay_a_mutation
    # The server accepts the request but closes without sending a response.
    assert_raises(EOFError) { @client.mailboxes.delete("a") }
    assert_equal 1, @requests.size
  end

  def test_missing_content_is_not_an_empty_download_or_successful_injection
    2.times { reply("", status: 204) }
    assert_raises(MailTd::ProtocolError) { @client.mailboxes.get_source("a", "m") }
    assert_raises(MailTd::ProtocolError) do
      @client.catch_all.inject_raw_email(domain: "mx.test", inbox: "qa", source: "Subject: Test\r\n\r\n")
    end
  end

  def test_does_not_send_token_to_redirect_target
    reply("", status: 302, headers: { "Location" => "#{@base_url}/untrusted" })
    assert_raises(MailTd::APIError) { @client.mailboxes.me }
    assert_equal 1, @requests.size
  end
end
