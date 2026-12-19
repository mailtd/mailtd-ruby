# frozen_string_literal: true

require_relative "test_helper"

class QuickTest < MailTdTest
  def setup
    super
    @guest = MailTd::Client.guest(base_url: @base_url)
  end

  def test_guest_solves_proof_and_reads_with_a_separate_client
    reply({ domains: [{ domain: "first.test" }, { domain: " MX.TEST ", default: true }] })
    reply_account
    started = Time.now.to_i
    account = @guest.quick

    received("GET", "/system-domains", token: nil)
    body = received("POST", "/accounts", token: nil).json
    assert_equal %w[address password pow], body.keys.sort
    assert_match(/\A[a-z0-9]{20}@mx\.test\z/, body["address"])
    assert_match(/\A(?=.*[A-Z])(?=.*[a-z])(?=.*[0-9])[A-Za-z0-9]{6}\z/, body["password"])
    assert_proof(body, 15)
    assert_operator body.dig("pow", "t"), :>=, started
    assert_equal body.except("pow").merge("id" => "a", "token" => "mailbox-token"), account
    refute_includes account.inspect, account["password"]
    refute_includes account.to_s, account["token"]

    reader = MailTd::Client.new(token: account.fetch("token"), base_url: @base_url)
    reply({ messages: [] })
    reader.mailboxes.list_messages(account.fetch("id"))
    received("GET", "/accounts/a/messages?page=1", token: "mailbox-token")
    reply({ domains: [] })
    @guest.mailboxes.list_system_domains
    received("GET", "/system-domains", token: nil)
  end

  def test_guest_step_up_keeps_credentials_and_refreshes_proof
    reply({ domains: [{ domain: "pro.test", default: true, pro_only: true }, { domain: "mx.test" }] })
    challenged_at = nil
    reply do
      challenged_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      challenge
    end
    reply_account
    account = @guest.quick
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - challenged_at, :>=, 1

    received("GET", "/system-domains", token: nil)
    first, second = Array.new(2) { received("POST", "/accounts", token: nil).json }
    assert_match(/@mx\.test\z/, first["address"])
    assert_equal first.except("pow"), second.except("pow")
    assert_proof(first, 15)
    assert_proof(second, 16, "challenge")
    assert_operator second.dig("pow", "t"), :>, first.dig("pow", "t")
    assert_equal "mailbox-token", account["token"]
  end

  def test_token_clients_use_normal_creation_even_without_an_api_token_prefix
    %w[td_test mailbox-token].each do |token|
      client = MailTd::Client.new(token:, base_url: @base_url)
      reply({ domains: [{ domain: "first.test" }, { domain: "other.test" }] })
      reply_account
      account = client.quick
      received("GET", "/system-domains", token:)
      body = received("POST", "/accounts", token:).json
      assert_equal account.slice("address", "password"), body
      assert_match(/@first\.test\z/, account["address"])
      reply({ domains: [] })
      client.mailboxes.list_system_domains
      received("GET", "/system-domains", token:)
    end
  end

  def test_bad_tokens_never_create_guests
    assert_raises(ArgumentError) { MailTd::Client.new }
    [nil, false, "", " ", "Bearer token", "a\nb"].each do |token|
      assert_raises(ArgumentError) { MailTd::Client.new(token:) }
    end
    assert_raises(ArgumentError) { MailTd::Client.guest(token: "td_test") }
  end

  def test_no_allowed_domain_stops_before_creation
    reply({ domains: [{ domain: "pro.test", pro_only: true }] })
    assert_raises(MailTd::ProtocolError) { @guest.quick }
    received("GET", "/system-domains", token: nil)
    assert_empty @requests
  end

  def test_invalid_challenges_do_not_replay
    [{ required_difficulty: 15 }, { required_difficulty: 24 }, { required_difficulty: 16.5 },
     { token: " " }, { token: nil }, { id: "a" }, { address: "other@mx.test" }].each do |fields|
      reply_domains
      reply(challenge.merge(fields))
      assert_raises(MailTd::ProtocolError) { @guest.quick }
      assert_equal 2, @requests.size
      @requests.clear
    end
    reply_domains
    reply(challenge, status: 201)
    assert_raises(MailTd::ProtocolError) { @guest.quick }
    assert_equal 2, @requests.size
  end

  def test_guest_stops_after_three_step_ups
    reply_domains
    4.times { |i| reply(challenge.merge(required_difficulty: 16 + i, token: "step-#{i}")) }
    assert_raises(MailTd::ProtocolError) { @guest.quick }
    received("GET", "/system-domains", token: nil)
    4.times do |i|
      body = received("POST", "/accounts", token: nil).json
      assert_proof(body, 15 + i, i.zero? ? nil : "step-#{i - 1}")
    end
    assert_empty @requests
  end

  def test_no_downgrade_or_retry_on_failure
    reply_domains
    reply(challenge)
    assert_raises(MailTd::ProtocolError) { @client.quick }
    received("GET", "/system-domains")
    refute received("POST", "/accounts").json.key?("pow")

    reply({ error: "limited" }, status: 429, headers: { "Retry-After" => "0" })
    assert_raises(MailTd::APIError) { @guest.quick }
    received("GET", "/system-domains", token: nil)

    reply_domains
    reply({ error: "limited" }, status: 429)
    assert_raises(MailTd::APIError) { @guest.quick }
    reply_domains
    assert_raises(EOFError) { @guest.quick }
    assert_equal 4, @requests.size
  end

  def test_challenge_token_cannot_be_a_mailbox_session
    reply({ domains: [{ domain: "mx.test" }] })
    reply(challenge)
    reply(status: 201) { |request| { id: "a", address: request.json["address"], token: "challenge" } }

    assert_raises(MailTd::ProtocolError) { @guest.quick }
    received("GET", "/system-domains", token: nil)
    2.times { received("POST", "/accounts", token: nil) }
  end

  def test_missing_or_mismatched_session_is_rejected
    [@guest, @client].each do |client|
      reply_domains
      reply(nil, status: 204)
      assert_raises(MailTd::ProtocolError) { client.quick }
      reply_domains
      reply({ id: "a", address: "other@mx.test", token: "mailbox-token" })
      error = assert_raises(MailTd::ProtocolError) { client.quick }
      refute_includes error.message, "mailbox-token"
      reply_domains
      reply { |request| { id: "a", address: request.json["address"] } }
      assert_raises(MailTd::ProtocolError) { client.quick }
      reply_domains
      reply { |request| { id: "a", address: request.json["address"], token: "bad\ntoken" } }
      assert_raises(MailTd::ProtocolError) { client.quick }
    end
  end

  private

  def reply_domains
    reply({ domains: [{ domain: "mx.test" }] })
  end

  def reply_account
    reply(status: 201) { |request| { id: "a", address: request.json["address"], token: "mailbox-token" } }
  end

  def challenge
    { status: "retry", required_difficulty: 16, token: "challenge", expires_at: Time.now.to_i + 300 }
  end

  def assert_proof(body, difficulty, token = nil)
    proof = body.fetch("pow")
    assert_equal(token ? %w[d n t token] : %w[d n t], proof.keys.sort)
    assert_equal token, proof["token"] if token
    assert_equal difficulty, proof["d"]
    assert_kind_of Integer, proof["t"]
    assert_operator proof["t"], :<=, Time.now.to_i
    assert_match(/\A\d+\z/, proof["n"])
    digest = Digest::SHA256.digest("#{body["address"].strip.downcase}#{proof["t"]}#{proof["n"]}")
    assert_equal "0" * difficulty, digest.unpack1("B*")[0, difficulty]
  end
end
