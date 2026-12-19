<p align="center">
  <a href="https://mail.td">
    <img src="https://mail.td/logo-readme.svg" width="180" alt="Mail.td">
  </a>
</p>

<p align="center">
  <a href="https://rubygems.org/gems/mailtd"><img src="https://img.shields.io/gem/v/mailtd" alt="RubyGems Version"></a>
  <a href="https://rubygems.org/gems/mailtd"><img src="https://img.shields.io/gem/dt/mailtd" alt="RubyGems Downloads"></a>
  <img src="https://img.shields.io/badge/Ruby-3.2%2B-CC342D" alt="Ruby 3.2+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-4C9A2A" alt="MIT License"></a>
</p>

# Mail.td Ruby SDK

Receive email in a password-protected mailbox or give each integration test its own private inbox.
Version 3 uses Ruby's `Net::HTTP` and `JSON` libraries to access the [Mail.td HTTP API v2](https://mail.td/api/v2/docs).

[Installation](#installation) · [Quick mailbox](#quick-mailbox) · [Private inboxes](#private-inboxes) · [Personal mailboxes](#personal-mailboxes) · [Live messages](#live-messages) · [Errors](#errors-and-retries)

## Installation

Requires Ruby 3.2 or later. Install the gem directly:

```bash
gem install mailtd
```

Or add it to your application's `Gemfile`:

```ruby
source "https://rubygems.org"

gem "mailtd", "~> 3.0"
```

Run `bundle install`. Save an example as `example.rb` and run `bundle exec ruby example.rb`.
The examples use the live API by default. JSON objects are returned as Ruby hashes with string keys.

## Quick mailbox

The generated password is six characters long and includes uppercase letters, lowercase letters and digits.

Create a random mailbox without an API token. The guest client solves proof of work automatically.
Use the returned mailbox token in a separate client to read messages.

```ruby
require "mailtd"

account = MailTd::Client.guest.quick
reader = MailTd::Client.new(token: account.fetch("token"))
puts "Send a test email to #{account.fetch('address')}"
message = reader.mailboxes.wait_for_email(account.fetch("id"), timeout: 60)
puts message ? "Message received" : "No message yet"
```

`quick` returns a hash with `"id"`, `"address"`, `"token"` and `"password"`.
Keep the token and generated password secret. Save the password securely to reopen the mailbox later.
The SDK chooses the default system domain or the first available one.
For a local server, pass `base_url: "http://127.0.0.1:8080"` to both `Client.guest` and `Client.new`.
The SDK appends `/api/v2` automatically.

### Using an API token

For authenticated examples, create a personal [API token](https://mail.td/pro/tokens) with
`personal_full` access. In Bash, enter it without saving it in shell history.

```bash
read -r -s -p "Mail.td API token: " MAILTD_TOKEN
echo
export MAILTD_TOKEN
```

An authenticated client uses its existing token and never falls back to guest creation.

```ruby
require "mailtd"

client = MailTd::Client.new(token: ENV.fetch("MAILTD_TOKEN"))
account = client.quick
reader = MailTd::Client.new(token: account.fetch("token"))
page = reader.mailboxes.list_messages(account.fetch("id"))
puts page.fetch("messages").size
```

## Private inboxes

Mail.td is receive-only. HTTP injection delivers a test message directly to your private inbox.
The example uses a unique address, checks for a routing rule that dropped the message
and verifies the stored subject by message ID. A workspace token with write access also works here.

```ruby
require "mailtd"
require "securerandom"

client = MailTd::Client.new(token: ENV.fetch("MAILTD_TOKEN"))
inboxes = client.catch_all
hosted = inboxes.active_hosted_domain
abort "No active hosted domain" unless hosted

domain = hosted.fetch("domain")
inbox = "invoice-#{SecureRandom.hex(6)}"
result = inboxes.inject_email(
  domain: domain,
  inbox: inbox,
  from: "billing@example.com",
  subject: "Monthly invoice #1042",
  text: "Your invoice is ready."
)
abort "A routing rule dropped the message" if result["dropped"]

message = inboxes.message(domain: domain, id: result.fetch("id")).get
raise "Unexpected invoice subject" unless message.fetch("subject") == "Monthly invoice #1042"

puts message.fetch("subject")
```

On success, the program prints `Monthly invoice #1042`.

To verify SMTP delivery instead, send a message from your application to `"#{inbox}@#{domain}"`.
Call `inboxes.wait_for_email(domain: domain, inbox: inbox, seconds: 30)` for one server-side wait.
Existing messages return immediately. An empty result returns `nil`.

## Personal mailboxes

Choose a new password for this mailbox. Keep it separate from your API token.

```bash
read -r -s -p "New mailbox password: " MAILTD_MAILBOX_PASSWORD
echo
export MAILTD_MAILBOX_PASSWORD
```

Each run creates a mailbox that remains available after the program exits.
Send an email with the subject `Hello Mail.td` to the printed address within 60 seconds.
The program prints the subject of the first message it receives.

```ruby
require "mailtd"
require "securerandom"

client = MailTd::Client.new(token: ENV.fetch("MAILTD_TOKEN"))
boxes = client.mailboxes
domain = boxes.list_available_domains.first
abort "No available mailbox domain" unless domain

address = "qa-#{SecureRandom.hex(6)}@#{domain.fetch('domain')}"
password = ENV.fetch("MAILTD_MAILBOX_PASSWORD")
account = boxes.create(address:, password:)
puts "Send a test email to #{account.fetch('address')}"

account_id = account.fetch("id")
first = boxes.wait_for_email(account_id, timeout: 60)
if first
  message = boxes.get_message(account_id, first.fetch("id"))
  puts message.fetch("subject")
else
  puts "No message arrived. Check mailbox #{account_id} later."
end
```

`list_available_domains` includes eligible system domains and your own verified custom domains.
Personal mailbox waits poll page one every two seconds. Use `get_source` and `download_attachment`
for the original bytes.

To reopen a mailbox, call `boxes.exchange_token(address: address, password: password)` with its address and password.
For a mailbox in your personal history, use `boxes.switch_history_mailbox(account_id)`.
Both return a mailbox token and leave the current client unchanged. Use a separate client
for the mailbox token and keep it out of logs.

## Live messages

With a workspace or personal API token, subscribe to the `qa` inbox across active private domains.
Use an exact domain instead of `"private"` to narrow the subscription.

```ruby
client.catch_all.stream_messages(domain: "private", inbox: "qa") do |event|
  puts event.fetch("id")
  break
end
```

The block runs on the calling thread. Remove `break` to keep receiving messages.
Exiting the block closes the connection. An unexpected disconnect raises `EOFError` or a
transport exception. A server drain raises `MailTd::APIError` with code `reconnect` and
a `retry_ms` hint in `details`. Reconnection is explicit. Check the inbox for missed messages
and deduplicate by ID after reconnecting.

## API guide

| Entry point | Operations |
| --- | --- |
| `client.quick` | Create a random mailbox and return its credentials |
| `client.mailboxes` | Manage personal mailboxes, messages, attachments and custom domains |
| `client.catch_all` | Inspect testing domains, inject email, wait for messages and run SMTP load tests |
| `client.catch_all.message(domain:, id:)` | Read headers, links, text, HTML, SMTP logs, attachments or the original email |
| `client.catch_all.rules(domain)` | Manage routing rules and inspect deliveries |
| `client.webhooks` | Manage outgoing webhooks, inbound endpoints and signing secrets |
| `client.workspace` | Manage team members and read usage and plan information |
| `client.tokens` | Create personal or scoped tokens, inspect access and revoke credentials |

For pagination, call `list_messages(domain:, inbox:, limit: 25)`, read `page.fetch("msgs")`
and pass `page["next_cursor"]` as `cursor:` on the next call until the cursor is absent or empty.
Use either `cursor:` or `skip:`. Passing `delete_after:` schedules deletion of the returned messages.

SMTP load tests count messages and discard their contents. Use `recipient_prefix` or
`header_token` only for test traffic. Pass the returned `session_id` to `stop_load_test` so a
delayed stop cannot end a newer session.

## Errors and retries

`MailTd::APIError` exposes `status`, `code`, `request_id`, `details` and `retry_after` (seconds).
A terminal SSE error can have HTTP status 200 because the connection was already open.

```ruby
begin
  puts client.workspace.plan.fetch("workspace_plan")
rescue MailTd::APIError => e
  warn "Mail.td HTTP #{e.status} (#{e.code}), request #{e.request_id}"
  raise
end
```

- `MailTd::ProtocolError` reports invalid JSON, missing message lists and malformed event frames.
  Network and TLS errors propagate to the caller.
- `quick` does not retry HTTP or network errors. A guest can answer up to three explicit
  challenges for a harder proof, waiting at least one second before each new attempt.
- The SDK retries read-only GET requests up to three times on HTTP 429 and 503. It honors
  `Retry-After` or `RateLimit-Reset` and reports delays over 30 seconds immediately. Without a
  hint, delays start at 0.5 seconds and double. Writes, reads with deletion, mailbox polling
  and SSE subscriptions are never replayed automatically.
- Pass `max_retries: 0` to disable retries. The default socket read and write timeout is
  30 seconds. A private long poll allows at least the requested wait plus 10 seconds.

### Troubleshooting

| Symptom | What to check |
| --- | --- |
| HTTP 400 on mailbox creation | Use 1–20 characters before `@`. Use lowercase ASCII letters, digits, dots, underscores or hyphens. Start and end with a letter or digit. |
| HTTP 401 or 403 | Check which token the client uses. A scoped workspace token only covers its workspace. |
| HTTP 429 on creation | Space creation attempts at least one second apart, including failed attempts. Respect the server's retry delay. |
| No message arrived | Check the recipient address and read the same mailbox again. Running the entire example creates a different address. |

## Development

From the gem directory, run `bundle install`, `bundle exec rake test` and `gem build mailtd.gemspec`.
Tests use a loopback HTTP server and require no Mail.td credentials.

## License

[MIT](LICENSE)
