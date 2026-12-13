# frozen_string_literal: true

module ThecoreBackendCommons
  # Sends a test email using the SMTP settings from ThecoreSettings.
  # Usable from the Rails console or via the rake task.
  #
  # From rails console:
  #   ThecoreBackendCommons::SmtpTester.call("you@example.com")
  #
  # From the shell:
  #   rails thecore_backend_commons:smtp:test[you@example.com]
  #
  # Prints the settings it uses (never the password) and returns true when the mail was delivered;
  # any problem (no recipient, no smtp.address, a delivery error) is printed as "ERROR: …" and
  # false is returned (BC-052, BC-053).
  class SmtpTester
    def self.call(recipient = nil)
      new(recipient).call
    end

    def initialize(recipient = nil)
      @recipient = recipient.to_s.strip.presence
    end

    def call
      validate!
      print_settings
      send_mail
    rescue ArgumentError => e
      puts "ERROR: #{e.message}"
      false
    end

    private

    def validate!
      raise ArgumentError, "No recipient given." if @recipient.blank?
      raise ArgumentError, "smtp.address is not configured in ThecoreSettings." if opts[:address].blank?
    end

    def print_settings
      puts "SMTP settings:"
      puts "  address:             #{opts[:address]}"
      puts "  port:                #{opts[:port]}"
      puts "  domain:              #{opts[:domain].inspect}"
      puts "  user_name:           #{opts[:user_name].inspect}"
      puts "  authentication:      #{opts[:authentication].inspect}"
      puts "  tls:                 #{opts[:tls]}"
      puts "  enable_starttls_auto:#{opts[:enable_starttls_auto]}"
      puts "  from:                #{from_address.inspect}"
      puts ""
      puts "Sending test email to: #{@recipient}"
    end

    def send_mail
      mail = Mail.new
      mail.from = from_address
      mail.to = @recipient
      mail.subject = "[#{app_name}] SMTP test — #{Time.current.strftime('%Y-%m-%d %H:%M:%S %Z')}"
      mail.body = body
      mail.delivery_method(:smtp, opts)
      mail.deliver!
      puts "OK: email delivered successfully."
      true
    rescue StandardError => e
      puts "ERROR: #{e.class}: #{e.message}"
      false
    end

    def body
      "This is an automated SMTP connectivity test sent from #{app_name}.\n\n" \
        "If you received this message, the SMTP configuration is working correctly.\n\n" \
        "Settings used:\n" \
        "  address: #{opts[:address]}\n" \
        "  port: #{opts[:port]}\n" \
        "  tls: #{opts[:tls]}\n" \
        "  auth: #{opts[:authentication].inspect}"
    end

    # smtp.from, else smtp.user_name, else noreply@localhost.
    def from_address
      [SmtpConfig.setting(:from), SmtpConfig.setting(:user_name)].map { |value| value.to_s.strip }
                                                                 .find(&:present?) || 'noreply@localhost'
    end

    def app_name
      ThecoreSettings::Setting.where(ns: "main", key: "app_name").pick(:raw).to_s.strip.presence || "Thecore"
    end

    def opts
      @opts ||= SmtpConfig.delivery_options
    end
  end
end
