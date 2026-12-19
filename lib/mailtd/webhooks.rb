# frozen_string_literal: true

module MailTd
  # Outbound webhook subscriptions and inbound HTTP endpoints.
  class Webhooks < Resource
    def list
      @http.get("/webhooks")
    end

    def get(id)
      @http.get(webhook_path(id))
    end

    def create(scope:, url:, kind: nil, name: nil, events: nil, domain_id: nil, subscribe_all: nil)
      body = { scope:, url:, kind:, name:, events:, domain_id:, subscribe_all: }.compact
      @http.write(:post, "/webhooks", body)
    end

    # Omitting domain_id preserves its current value. Passing nil clears the binding.
    def update(id, **changes)
      @http.write(:put, webhook_path(id), changes)
    end

    def delete(id)
      @http.write(:delete, webhook_path(id))
    end

    def rotate_secret(id)
      @http.write(:post, "#{webhook_path(id)}/rotate")
    end

    def enable(id)
      @http.write(:post, "#{webhook_path(id)}/enable")
    end

    def disable(id)
      @http.write(:post, "#{webhook_path(id)}/disable")
    end

    def deliveries(id)
      @http.get("#{webhook_path(id)}/deliveries")
    end

    def test(id)
      @http.write(:post, "#{webhook_path(id)}/test")
    end

    def list_inbound
      @http.get("/inbound-endpoints")
    end

    def get_inbound(id)
      @http.get(inbound_path(id))
    end

    def create_inbound(domain_id:, name: nil, hmac_provider: nil, signing_secret: nil)
      body = { domain_id:, name:, hmac_provider:, signing_secret: }.compact
      @http.write(:post, "/inbound-endpoints", body)
    end

    def rotate_inbound_secret(id, signing_secret: nil)
      body = { signing_secret: } unless signing_secret.nil?
      @http.write(:post, "#{inbound_path(id)}/rotate", body)
    end

    def delete_inbound(id)
      @http.write(:delete, inbound_path(id))
    end

    private

    def webhook_path(id)
      "/webhooks/#{segment(id)}"
    end

    def inbound_path(id)
      "/inbound-endpoints/#{segment(id)}"
    end
  end
end
