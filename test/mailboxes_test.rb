# frozen_string_literal: true

require_relative "test_helper"

class MailboxesTest < MailTdTest
  def test_available_domains_exclude_unverified_and_duplicate_entries
    reply({ domains: [{ domain: "mx.test", default: true }] })
    reply({ status: "active", downgraded: false })
    reply({ domains: [
      { domain: "MX.TEST", verify_status: "verified" },
      { domain: "pending.test", verify_status: "pending" },
      { domain: "mine.test", verify_status: "verified", verify_token: "secret" }
    ] })

    domains = @client.mailboxes.list_available_domains
    assert_equal %w[mx.test mine.test], domains.map { |row| row.fetch("domain") }
    assert domains.first.fetch("default")
    assert domains.last.fetch("custom")
    refute_includes domains.to_s, "secret"
    received("GET", "/system-domains")
    received("GET", "/user/me")
    received("GET", "/user/domains")
  end

  def test_downgraded_account_never_queries_custom_domains
    reply({ domains: [] })
    reply({ status: "active", downgraded: true })

    assert_empty @client.mailboxes.list_available_domains
    assert_equal 2, @requests.size
  end

  def test_create_read_and_download
    boxes = @client.mailboxes
    address = "qa-1@mx.test"
    reply({ id: "a", address:, token: "mailbox-token" }, status: 201)
    reply({ messages: [{ id: "m", is_read: false }], page: 1 })
    reply({ id: "m", text_body: "hello" })
    bytes = "\x00\xff\r\n".b
    reply(bytes, headers: { "Content-Type" => "application/octet-stream" })
    reply("", status: 204)

    account = boxes.create(address:, password: "test-password")
    assert_equal "mailbox-token", account.fetch("token")
    assert_equal({ "address" => address, "password" => "test-password" }, received("POST", "/accounts").json)
    first = boxes.wait_for_email(account.fetch("id"), timeout: 3)
    refute first.fetch("is_read")
    received("GET", "/accounts/a/messages?page=1")
    assert_equal "hello", boxes.get_message("a", first.fetch("id")).fetch("text_body")
    received("GET", "/accounts/a/messages/m")
    assert_equal bytes, boxes.download_attachment("a", "m", index: 0)
    received("GET", "/accounts/a/messages/m/attachments/0")
    assert_nil boxes.mark_read("a", "m")
    received("PUT", "/accounts/a/messages/m/read")
  end

  def test_reopen_mailbox_preserves_client_credentials
    boxes = @client.mailboxes
    address = "qa-1@mx.test"
    reply({ id: "a", address:, token: "login" })
    reply({ id: "a", address:, token: "reopened" })

    login = boxes.exchange_token(address:, password: "test-password")
    assert_equal "login", login.fetch("token")
    assert_equal({ "address" => address, "password" => "test-password" }, received("POST", "/token").json)
    assert_equal "reopened", boxes.switch_history_mailbox(login.fetch("id")).fetch("token")
    assert_empty received("POST", "/history/mailboxes/a/switch").body
  end

  def test_rejects_incomplete_mailbox_session
    reply({ id: "a", address: "qa-1@mx.test" })
    assert_raises(MailTd::ProtocolError) { @client.mailboxes.switch_history_mailbox("a") }
  end

  def test_malformed_success_is_not_an_empty_mailbox
    reply({ messages: nil })
    assert_raises(MailTd::ProtocolError) { @client.mailboxes.wait_for_email("a") }
    reply("not-json")
    assert_raises(MailTd::ProtocolError) { @client.mailboxes.list_messages("a") }
  end
end
