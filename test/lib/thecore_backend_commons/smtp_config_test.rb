# frozen_string_literal: true

require 'test_helper'

# SMTP delivery options read from ThecoreSettings (ns: smtp) at every call (BC-046..BC-050).
module ThecoreBackendCommons
  class SmtpConfigTest < ActiveSupport::TestCase
    setup { ThecoreSettings::Setting.where(ns: 'smtp').delete_all }

    def set(key, raw)
      ThecoreSettings::Setting.find_or_initialize_by(ns: 'smtp', key: key.to_s).update!(raw: raw)
    end

    test 'BC-046 with no smtp rows the options are port 587 with STARTTLS' do
      assert_equal({ port: 587, tls: false, enable_starttls_auto: true }, SmtpConfig.delivery_options)
    end

    test 'BC-046 every string is stripped and a blank one dropped' do
      set(:address, ' smtp.example.com ')
      set(:domain, ' example.com ')
      set(:user_name, '   ')

      expected = { address: 'smtp.example.com', port: 587, domain: 'example.com', tls: false,
                   enable_starttls_auto: true }
      assert_equal expected, SmtpConfig.delivery_options
    end

    test 'BC-046 the settings are read at every call' do
      set(:address, 'one.example.com')
      assert_equal 'one.example.com', SmtpConfig.delivery_options[:address]

      set(:address, 'two.example.com')
      assert_equal 'two.example.com', SmtpConfig.delivery_options[:address]
    end
  end
end
