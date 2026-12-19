# frozen_string_literal: true

require_relative "lib/mailtd/version"

Gem::Specification.new do |spec|
  spec.name = "mailtd"
  spec.version = MailTd::VERSION
  spec.authors = ["Mail.td"]
  spec.summary = "Ruby client for Mail.td mailboxes and private email testing"
  spec.homepage = "https://mail.td/api"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.metadata = {
    "homepage_uri" => "https://mail.td/api",
    "source_code_uri" => "https://github.com/mailtd/mailtd-ruby",
    "documentation_uri" => "https://mail.td/api/v2/docs",
    "allowed_push_host" => "https://rubygems.org"
  }

  spec.files = Dir["lib/**/*.rb"] + %w[README.md LICENSE]
  spec.add_dependency "json", ">= 2.6", "< 3"
  spec.add_dependency "net-http", ">= 0.6", "< 1"
end
