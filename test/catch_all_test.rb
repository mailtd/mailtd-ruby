# frozen_string_literal: true

require_relative "test_helper"

class CatchAllTest < MailTdTest
  def test_inject_and_fetch_the_exact_message
    reply({ domains: [{ domain: "qa.test", is_hosted_subdomain: true, status: "active" }] })
    reply({ id: "m", status: "ok" })
    reply({ id: "m", text_plain: "你好" })

    ca = @client.catch_all
    domain = ca.active_hosted_domain.fetch("domain")
    result = ca.inject_email(domain:, inbox: "qa+1", from: "app@example.test", subject: "Hi", text: "你好")
    message = ca.message(domain:, id: result.fetch("id")).get
    assert_equal "你好", message.fetch("text_plain")
    received("GET", "/domains")
    assert_equal "你好", received("POST", "/domains/qa.test/inboxes/qa%2B1").json.fetch("text")
    received("GET", "/domains/qa.test/messages/m")
  end

  def test_raw_injection_preserves_bytes_and_drop_has_no_message_id
    reply({ status: "dropped", dropped: true })
    raw = "Subject: raw\r\n\r\n\x00\xff".b
    result = @client.catch_all.inject_raw_email(domain: "mx.test", inbox: "qa", source: raw)
    assert result.fetch("dropped")
    refute result.key?("id")
    request = received("POST", "/domains/mx.test/inboxes/qa")
    assert_equal "message/rfc822", request.headers["content-type"]
    assert_equal raw, request.body
  end

  def test_long_poll_and_cursor_pagination
    reply({ msgs: [] })
    reply({ msgs: [{ id: "m" }], next_cursor: "n" })
    ca = @client.catch_all
    assert_nil ca.wait_for_email(domain: "private", inbox: "qa", seconds: 60)
    received("GET", "/domains/private/inboxes/qa?limit=1&wait=60s")
    page = ca.list_messages(domain: "private", cursor: "a+b/=", full: false)
    assert_equal "n", page.fetch("next_cursor")
    received("GET", "/domains/private/inboxes/*?cursor=a%2Bb%2F%3D&full=false")
    assert_raises(ArgumentError) { ca.list_messages(domain: "private", cursor: "c", skip: 0) }
    assert_raises(ArgumentError) { ca.inject_raw_email(domain: "private", inbox: "*", source: "raw") }
    assert_empty @requests
  end

  def test_load_test_targets_a_single_session
    reply({ active: true, session_id: "s+1" })
    reply({ stopped: true })
    ca = @client.catch_all
    session = ca.start_load_test(domain: "mx.test", duration_minutes: 5)
    ca.stop_load_test(domain: "mx.test", session_id: session.fetch("session_id"))
    assert_equal 5, received("POST", "/domains/mx.test/load-test/start").json.fetch("duration_minutes")
    received("POST", "/domains/mx.test/load-test/stop?session_id=s%2B1")
  end
end
