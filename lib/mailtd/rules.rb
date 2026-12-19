# frozen_string_literal: true

module MailTd
  # Routing rules for one testing domain.
  class Rules < Resource
    def initialize(transport, path)
      super(transport)
      @path = path
    end

    def list
      @http.get(@path)
    end

    def get(id)
      @http.get(rule_path(id))
    end

    def create(name:, match_type:, actions:, conditions: [], priority: nil, enabled: true)
      body = { name:, match_type:, actions:, conditions:, priority:, enabled: }.compact
      @http.write(:post, @path, body)
    end

    def update(id, **changes)
      @http.write(:put, rule_path(id), changes)
    end

    def delete(id)
      @http.write(:delete, rule_path(id))
    end

    def enable(id)
      @http.write(:post, "#{rule_path(id)}/enable")
    end

    def disable(id)
      @http.write(:post, "#{rule_path(id)}/disable")
    end

    def deliveries(id)
      @http.get("#{rule_path(id)}/deliveries")
    end

    private

    def rule_path(id)
      "#{@path}/#{segment(id)}"
    end
  end
end
