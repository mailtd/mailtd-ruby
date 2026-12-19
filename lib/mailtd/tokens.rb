# frozen_string_literal: true

module MailTd
  # Save the plaintext token at creation time. Subsequent reads return metadata only.
  class Tokens < Resource
    def list
      @http.get("/tokens")
    end

    def get(id)
      @http.get("/tokens/#{segment(id)}")
    end

    def create_personal(name:)
      @http.write(:post, "/tokens", { name:, access_mode: "personal_full" })
    end

    def create_scoped(name:, scope:)
      unless %w[read write admin].include?(scope.to_s)
        raise ArgumentError, "Expected read, write or admin scope"
      end

      @http.write(:post, "/tokens", { name:, access_mode: "catchall_scoped", scope: scope.to_s })
    end

    def revoke(id)
      @http.write(:delete, "/tokens/#{segment(id)}")
    end
  end
end
