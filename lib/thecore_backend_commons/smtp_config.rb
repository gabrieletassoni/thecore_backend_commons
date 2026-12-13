# frozen_string_literal: true

module ThecoreBackendCommons
  # Reads SMTP settings from ThecoreSettings (ns: :smtp) and builds the
  # delivery_options hash for ActionMailer / Net::SMTP, at every call (no restart).
  #
  # Port 465  → SMTPS (implicit TLS from the first byte): tls: true.
  # Any other → STARTTLS (plain connection upgraded after banner): enable_starttls_auto.
  # The two modes are mutually exclusive; mixing them causes a ReadTimeout.
  module SmtpConfig
    DEFAULT_PORT = 587
    FALSY_STRINGS = %w[false f 0 no off n].freeze

    module_function

    def setting(key)
      ThecoreSettings::Setting.find_by(ns: :smtp, key: key)&.raw
    end

    def delivery_options
      auth = setting(:authentication).to_s.strip.downcase
      auth = nil if auth.empty? || auth == 'none'
      port = self.port
      smtps = port == 465
      opts = {
        address: setting(:address),
        port: port,
        domain: setting(:domain),
        user_name: setting(:user_name),
        authentication: auth&.to_sym,
        tls: smtps,
        enable_starttls_auto: !smtps && FALSY_STRINGS.exclude?(setting(:enable_starttls_auto).to_s.downcase.strip)
      }
      opts.transform_values! { |v| v.is_a?(String) ? v.strip.presence : v }
      # The password is taken as written: spaces may be part of it (BC-050).
      opts[:password] = setting(:password).presence if opts[:authentication]
      opts.delete(:user_name) unless opts[:authentication]
      opts.compact
    end

    # smtp.port when it is a whole number, else 587 (BC-047).
    def port
      Integer(setting(:port).to_s.strip, 10, exception: false) || DEFAULT_PORT
    end
  end
end
