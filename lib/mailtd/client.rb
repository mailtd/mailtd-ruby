# frozen_string_literal: true

module MailTd
  # One client per credential. Requests do not share mutable headers or sockets.
  class Client
    API_URL = "https://api.mail.td/api/v2"

    attr_reader :mailboxes, :catch_all, :webhooks, :tokens, :workspace

    def initialize(token:, base_url: API_URL, timeout: 30, max_retries: 3)
      transport = Transport.new(token:, base_url:, timeout:, max_retries:)
      @mailboxes = Mailboxes.new(transport)
      @catch_all = CatchAll.new(transport)
      @webhooks = Webhooks.new(transport)
      @tokens = Tokens.new(transport)
      @workspace = Workspace.new(transport)
    end
  end
end
