# frozen_string_literal: true

require_relative "test_helper"

class ManagementTest < MailTdTest
  def test_webhook_patch_preserves_the_distinction_between_absent_and_null
    2.times { reply }
    @client.webhooks.update("w", name: "QA", enabled: false)
    @client.webhooks.update("w", domain_id: nil)

    assert_equal({ "name" => "QA", "enabled" => false }, received("PUT", "/webhooks/w").json)
    assert_equal({ "domain_id" => nil }, received("PUT", "/webhooks/w").json)
  end

  def test_inbound_secret_rotation_can_use_the_server_default
    2.times { reply }
    @client.webhooks.rotate_inbound_secret("in")
    @client.webhooks.rotate_inbound_secret("in", signing_secret: "example")

    assert_empty received("POST", "/inbound-endpoints/in/rotate").body
    assert_equal({ "signing_secret" => "example" }, received("POST", "/inbound-endpoints/in/rotate").json)
  end

  def test_scope_and_membership_are_independent
    2.times { reply }
    @client.tokens.create_scoped(name: "ci", scope: :read)
    @client.workspace.update_member_role("a", role: :viewer)

    token = received("POST", "/tokens").json
    assert_equal "catchall_scoped", token.fetch("access_mode")
    assert_equal "read", token.fetch("scope")
    assert_equal "viewer", received("PATCH", "/team/members/a").json.fetch("role")
    assert_raises(ArgumentError) { @client.workspace.invite_member(email: "qa@mx.test", role: :owner) }
    assert_raises(ArgumentError) { @client.tokens.create_scoped(name: "ci", scope: :viewer) }
    assert_empty @requests
  end

  def test_rule_changes_apply_to_the_selected_domain
    2.times { reply }
    rules = @client.catch_all.rules("mx.test")
    rules.create(name: "Ignore", match_type: "ALWAYS_MATCH", actions: [{ action: "DROP" }], enabled: false)
    rules.enable("r")

    body = received("POST", "/domains/mx.test/rules").json
    refute body.fetch("enabled")
    refute body.key?("priority")
    received("POST", "/domains/mx.test/rules/r/enable")
  end
end
