# frozen_string_literal: true

require_relative "proof_of_work"

module MailTd
  # Password-protected personal mailboxes, including mail on verified custom domains.
  class Mailboxes < Resource
    POLL_INTERVAL = 2

    def list_system_domains(retries: true)
      rows(@http.get("/system-domains", retries:), "domains").filter_map do |item|
        next if @http.guest? && item["pro_only"]

        domain_name(item)
        item.slice("id", "domain", "default", "pro_only", "sort_order")
      end
    end

    # Only the owner's verified domains belong here. Never return verification records.
    def list_available_domains
      domains = list_system_domains
      return domains unless @http.api_token?

      user = me
      return domains unless user["status"] == "active" && user["downgraded"] == false

      seen = domains.to_h { |item| [item.fetch("domain").downcase, true] }
      rows(list_custom_domains, "domains").each do |item|
        next unless item["verify_status"] == "verified"

        name = domain_name(item).downcase
        next if seen[name]

        seen[name] = true
        domains << item.slice("id", "domain").merge("custom" => true)
      end
      domains
    end

    def create(address:, password:)
      validate_password(password)
      account = if @http.guest?
                  ProofOfWork.create(@http, address:, password:)
                else
                  @http.write(:post, "/accounts", { address:, password: })
                end
      validate_session(account)
    end

    # Issue a mailbox token without changing the client's current credential.
    def exchange_token(address:, password:)
      validate_password(password)
      validate_session(@http.write(:post, "/token", { address:, password: }))
    end

    def switch_history_mailbox(account_id)
      validate_session(@http.write(:post, "/history/mailboxes/#{segment(account_id)}/switch"))
    end

    def get(account_id)
      @http.get(account_path(account_id))
    end

    def delete(account_id)
      @http.write(:delete, account_path(account_id))
    end

    def reset_password(account_id, password:)
      @http.write(:put, "#{account_path(account_id)}/reset-password", { password: })
    end

    def list_messages(account_id, page: 1)
      raise ArgumentError, "Pages start at 1" unless page.is_a?(Integer) && page.positive?

      result = @http.get(messages_path(account_id), params: { page: })
      rows(result, "messages")
      result
    end

    # Poll the newest page. Return nil only after successful, empty responses.
    def wait_for_email(account_id, timeout: 60)
      timeout = Float(timeout)
      raise ArgumentError, "Expected a positive timeout" unless timeout.finite? && timeout.positive?

      path = messages_path(account_id)
      deadline = monotonic_time + timeout
      loop do
        remaining = deadline - monotonic_time
        return if remaining <= 0

        result = @http.get(path, params: { page: 1 }, timeout: [remaining, @http.timeout].min, retries: false)
        first = rows(result, "messages").first
        return first if first

        remaining = deadline - monotonic_time
        return if remaining <= 0

        sleep([remaining, POLL_INTERVAL].min)
      end
    end

    def get_message(account_id, message_id)
      @http.get(message_path(account_id, message_id))
    end

    def get_source(account_id, message_id)
      @http.get("#{message_path(account_id, message_id)}/source", accept: "message/rfc822")
    end

    def download_attachment(account_id, message_id, index:)
      raise ArgumentError, "Expected a nonnegative attachment index" unless index.is_a?(Integer) && index >= 0

      @http.get("#{message_path(account_id, message_id)}/attachments/#{index}", accept: "*/*")
    end

    def mark_read(account_id, message_id)
      @http.write(:put, "#{message_path(account_id, message_id)}/read")
    end

    def mark_many_read(account_id, ids:)
      raise ArgumentError, "Provide 1 to 200 message IDs" unless ids.is_a?(Array) && ids.size.between?(1, 200)

      @http.write(:put, "#{messages_path(account_id)}/read", { ids: })
    end

    def mark_all_read(account_id)
      @http.write(:put, "#{messages_path(account_id)}/read", { all: true })
    end

    def delete_message(account_id, message_id)
      @http.write(:delete, message_path(account_id, message_id))
    end

    def clear_messages(account_id)
      @http.write(:delete, messages_path(account_id))
    end

    def me
      @http.get("/user/me")
    end

    def list_accounts(cursor: nil, search: nil)
      @http.get("/user/accounts", params: { cursor:, q: search })
    end

    def history(cursor: nil, search: nil, page_size: nil)
      @http.get("/history/mailboxes", params: { cursor:, q: search, page_size: })
    end

    def list_custom_domains
      @http.get("/user/domains")
    end

    def add_custom_domain(domain)
      @http.write(:post, "/user/domains", { domain: })
    end

    def verify_custom_domain(id)
      @http.write(:post, "/user/domains/#{segment(id)}/verify")
    end

    def delete_custom_domain(id)
      @http.write(:delete, "/user/domains/#{segment(id)}")
    end

    private

    def validate_password(password)
      raise ArgumentError, "Expected a mailbox password" unless password.is_a?(String) && !password.empty?
    end

    def validate_session(account)
      raise ProtocolError, "Unexpected mailbox proof challenge" if account && account["status"] == "retry"

      unless account && Transport.valid_token?(account["token"]) &&
             %w[id address].all? { |key| account[key].is_a?(String) && !account[key].strip.empty? }
        raise ProtocolError, "Incomplete mailbox session"
      end

      account
    end

    def monotonic_time
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def domain_name(item)
      name = item["domain"]
      raise ProtocolError, "Missing mailbox domain" unless name.is_a?(String) && !name.strip.empty?

      name
    end

    def account_path(id)
      "/accounts/#{segment(id)}"
    end

    def messages_path(account_id)
      "#{account_path(account_id)}/messages"
    end

    def message_path(account_id, message_id)
      "#{messages_path(account_id)}/#{segment(message_id)}"
    end
  end
end
