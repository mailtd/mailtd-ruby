# frozen_string_literal: true

require "securerandom"

module MailTd
  # One client per credential. Requests do not share mutable headers or sockets.
  class Client
    API_URL = "https://api.mail.td/api/v2"

    attr_reader :mailboxes, :catch_all, :webhooks, :tokens, :workspace

    def self.guest(**options)
      raise ArgumentError, "Guest clients do not accept a token" if options.key?(:token)

      new(token: Transport::GUEST, **options)
    end

    def initialize(token:, base_url: API_URL, timeout: 30, max_retries: 3)
      transport = Transport.new(token:, base_url:, timeout:, max_retries:)
      @mailboxes = Mailboxes.new(transport)
      @catch_all = CatchAll.new(transport)
      @webhooks = Webhooks.new(transport)
      @tokens = Tokens.new(transport)
      @workspace = Workspace.new(transport)
    end

    def quick
      domains = mailboxes.list_system_domains(retries: false)
      domain = domains.find { |item| item["default"] == true } || domains.first
      raise ProtocolError, "No available system domain" unless domain

      address = "#{SecureRandom.hex(10)}@#{domain.fetch('domain').strip.downcase}"
      password = quick_password
      account = mailboxes.create(address:, password:)
      raise ProtocolError, "Mailbox address mismatch" unless account["address"] == address

      Credentials[account.slice("id", "address", "token").merge("password" => password)]
    end

    private

    def quick_password
      loop do
        password = SecureRandom.alphanumeric(6)
        return password if password.match?(/[A-Z]/) && password.match?(/[a-z]/) && password.match?(/[0-9]/)
      end
    end

    class Credentials < Hash
      def inspect
        "#<MailTd::Client::Credentials [REDACTED]>"
      end
      alias to_s inspect
    end
    private_constant :Credentials
  end
end
