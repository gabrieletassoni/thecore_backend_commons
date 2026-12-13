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

    test 'BC-047 port 465 is SMTPS, any other port STARTTLS; blank or non-numeric means 587' do
      set(:port, '465')
      set(:enable_starttls_auto, 'true')
      assert_equal [465, true, false], SmtpConfig.delivery_options.values_at(:port, :tls, :enable_starttls_auto)

      %w[587 25 2525].each do |port|
        set(:port, port)
        assert_equal [port.to_i, false], SmtpConfig.delivery_options.values_at(:port, :tls), port
      end

      ['', 'abc', ' '].each do |port|
        set(:port, port)
        assert_equal 587, SmtpConfig.delivery_options[:port], port.inspect
      end
    end

    test 'BC-048 credentials only with an authentication, which is downcased' do
      set(:user_name, 'u')
      set(:password, 'p')

      ['', 'none', 'NONE'].each do |auth|
        set(:authentication, auth)
        assert_not SmtpConfig.delivery_options.key?(:user_name), auth.inspect
        assert_empty SmtpConfig.delivery_options.slice(:authentication, :user_name, :password), auth.inspect
      end

      set(:authentication, 'plain')
      assert_equal({ authentication: :plain, user_name: 'u', password: 'p' },
                   SmtpConfig.delivery_options.slice(:authentication, :user_name, :password))

      set(:authentication, 'LOGIN')
      assert_equal :login, SmtpConfig.delivery_options[:authentication]
    end

    test 'BC-049 false, f, 0, no, off and n turn STARTTLS off; anything else keeps it on' do
      ['false', 'False', 'f', '0', 'no', ' OFF ', 'n'].each do |raw|
        set(:enable_starttls_auto, raw)
        assert_equal false, SmtpConfig.delivery_options[:enable_starttls_auto], raw.inspect
      end

      ['true', 'yes', ''].each do |raw|
        set(:enable_starttls_auto, raw)
        assert_equal true, SmtpConfig.delivery_options[:enable_starttls_auto], raw.inspect
      end
    end

    test 'BC-050 the password is never stripped' do
      set(:authentication, 'plain')
      set(:user_name, ' u ')
      set(:password, ' p w ')

      assert_equal ['u', ' p w '], SmtpConfig.delivery_options.values_at(:user_name, :password)
    end
  end
end
