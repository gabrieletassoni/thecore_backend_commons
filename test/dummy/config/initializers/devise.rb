# frozen_string_literal: true

# The host's Devise initializer (thecore ADR 0014 kind C: every host has one, written by
# thecore_generators): thecore_auth_commons' User calls `devise`, which needs Devise's Active Record
# ORM loaded.
Devise.setup do |config|
  config.mailer_sender = 'test@example.com'
  require 'devise/orm/active_record'
  config.case_insensitive_keys = [:email]
  config.strip_whitespace_keys = [:email]
  config.stretches = 1
  config.password_length = 8..128
  config.email_regexp = /\A[^@\s]+@[^@\s]+\z/
end
