# frozen_string_literal: true

module MailTd
  # Private testing domains, inboxes, routing rules and SMTP load tests.
  class CatchAll < Resource
    def list_domains
      result = @http.get("/domains")
      rows(result, "domains")
      result
    end

    def active_hosted_domain
      list_domains.fetch("domains").find do |item|
        item["is_hosted_subdomain"] && item["status"] == "active"
      end
    end

    def get_domain(domain)
      @http.get(domain_path(domain))
    end

    def create_domain(domain)
      @http.write(:post, "/domains", { domain: })
    end

    def verify_domain(domain)
      @http.write(:post, "#{domain_path(domain)}/verify")
    end

    def switch_domain_mode(domain, target_mode:)
      @http.write(:post, "#{domain_path(domain)}/switch-mode", { target_mode: })
    end

    def delete_domain(domain)
      @http.write(:delete, domain_path(domain))
    end

    # "private" spans active domains. "*" selects all inboxes on those domains.
    def list_messages(domain:, inbox: "*", cursor: nil, skip: nil, limit: nil, sort: nil,
                      decode_subject: nil, full: nil, tag: nil, wait: nil, delete_after: nil)
      raise ArgumentError, "Use cursor or skip" if cursor && skip
      if wait && !(wait.is_a?(Integer) && wait.between?(1, 60))
        raise ArgumentError, "wait must be a whole number of seconds between 1 and 60"
      end

      params = { cursor:, skip:, limit:, sort:, decode_subject:, full:, tag:,
                 wait: wait && "#{wait}s", delete: delete_after }
      timeout = wait ? [@http.timeout, wait + 10].max : @http.timeout
      result = @http.get(inbox_path(domain, inbox), params:, timeout:)
      rows(result, "msgs")
      result
    end

    # A single long poll also returns messages already present when the request starts.
    def wait_for_email(domain:, inbox:, seconds: 30)
      list_messages(domain:, inbox:, wait: seconds, limit: 1).fetch("msgs").first
    end

    def inject_email(domain:, inbox:, from:, subject:, text: nil, html: nil, headers: nil)
      payload = { from:, subject:, text:, html:, headers: }.compact
      inject(domain, inbox, payload)
    end

    def inject_raw_email(domain:, inbox:, source:)
      raise ArgumentError, "Expected RFC 5322 bytes" unless source.is_a?(String)

      inject(domain, inbox, source, raw: true)
    end

    # Build a reference without fetching a message or its attachments.
    def message(domain:, id:, inbox: nil)
      path = inbox ? inbox_path(domain, inbox) : domain_path(domain)
      PrivateMessage.new(@http, "#{path}/messages/#{segment(id)}")
    end

    def delete_inbox(domain:, inbox:)
      raise ArgumentError, "Use delete_all_inboxes explicitly" if inbox.to_s == "*"

      @http.write(:delete, inbox_path(domain, inbox))
    end

    def delete_all_inboxes(domain:)
      @http.write(:delete, "#{domain_path(domain)}/inboxes")
    end

    # Break out of the block to close the connection. No background reader is spawned.
    def stream_messages(domain:, inbox: "*", &block)
      raise ArgumentError, "Supply a block to consume inbox events" unless block

      path = "#{domain_path(domain)}/stream"
      path += "/#{segment(inbox)}" unless inbox == "*"
      stream = InboxStream.new(&block)
      @http.stream(path) { |chunk| stream.feed(chunk) }
    end

    def rules(domain)
      Rules.new(@http, "#{domain_path(domain)}/rules")
    end

    def start_load_test(domain:, duration_minutes: 0)
      @http.write(:post, "#{domain_path(domain)}/load-test/start", { duration_minutes: })
    end

    def load_test_status(domain:)
      @http.get("#{domain_path(domain)}/load-test/status")
    end

    # An explicit ID prevents a delayed stop from ending a newer session.
    def stop_load_test(domain:, session_id:)
      raise ArgumentError, "Missing load test session ID" if session_id.to_s.strip.empty?

      @http.write(:post, "#{domain_path(domain)}/load-test/stop", params: { session_id: })
    end

    private

    def inject(domain, inbox, payload, raw: false)
      if domain.to_s.casecmp?("private") || inbox.to_s == "*"
        raise ArgumentError, "Injection requires an exact private domain and inbox"
      end

      result = @http.write(:post, inbox_path(domain, inbox), payload, raw:)
      return result if result && result["dropped"] == true

      id = result && result["id"]
      raise ProtocolError, "Missing injected message ID" unless id.is_a?(String) && !id.empty?

      result
    end

    def domain_path(domain)
      "/domains/#{segment(domain)}"
    end

    def inbox_path(domain, inbox)
      "#{domain_path(domain)}/inboxes/#{segment(inbox)}"
    end
  end
end
