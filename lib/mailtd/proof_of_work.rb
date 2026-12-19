# frozen_string_literal: true

require "digest/sha2"

module MailTd
  module ProofOfWork
    MAX_STEP_UPS = 3
    MAX_DIFFICULTY = 23

    def self.create(http, address:, password:)
      difficulty = 15
      tokens = []
      loop do
        pow = solve(address, difficulty)
        pow[:token] = tokens.last unless tokens.empty?
        status, response = http.write(:post, "/accounts", { address:, password:, pow: }, with_status: true)
        return unless response

        token = response["token"]
        raise ProtocolError, "Reused mailbox challenge token" if tokens.include?(token)
        return response unless status == 200 && response["status"] == "retry"

        required = response["required_difficulty"]
        if response.key?("id") || response.key?("address") ||
           !required.is_a?(Integer) || !required.between?(difficulty + 1, MAX_DIFFICULTY) ||
           !Transport.valid_token?(token) || token.bytesize > 512
          raise ProtocolError, "Invalid mailbox proof challenge"
        end
        raise ProtocolError, "Mailbox proof challenge limit reached" if tokens.size >= MAX_STEP_UPS

        difficulty = required
        tokens << token
        # The challenge counts against the server's one-second creation window.
        sleep(1)
      end
    end

    def self.solve(address, difficulty)
      timestamp = Time.now.to_i
      prefix = "#{address.strip.downcase}#{timestamp}"
      limit = 1 << (32 - difficulty)
      digest = Digest::SHA256.new
      nonce = 0
      loop do
        candidate = nonce.to_s
        if digest.digest(prefix + candidate).unpack1("N") < limit
          return { t: timestamp, n: candidate, d: difficulty }
        end

        nonce += 1
        sleep(0) if (nonce % 1024).zero? && Fiber.scheduler
      end
    end
  end
  private_constant :ProofOfWork
end
