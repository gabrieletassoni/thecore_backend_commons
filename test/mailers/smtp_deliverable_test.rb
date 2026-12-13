# frozen_string_literal: true

require 'test_helper'

class SmtpProbeMailer < ApplicationMailer
  include SmtpDeliverable

  PROBE = 'Probe'

  def probe
    mail(to: 'you@example.com', from: smtp_setting(:from) || 'app@example.com', subject: PROBE, body: PROBE)
  end

  def from_setting = smtp_setting(:from)
end

# BC-051: a mailer with SmtpDeliverable delivers through the smtp settings when smtp.address is set,
# else through the host's own delivery method (#17).
class SmtpDeliverableTest < ActiveSupport::TestCase
  setup { ThecoreSettings::Setting.where(ns: 'smtp').delete_all }

  def set(key, raw)
    ThecoreSettings::Setting.find_or_initialize_by(ns: 'smtp', key: key.to_s).update!(raw: raw)
  end

  test "BC-051 with smtp.address set the message is delivered with SmtpConfig's options" do
    set(:address, 'smtp.example.com')
    set(:port, '2525')

    method = SmtpProbeMailer.probe.message.delivery_method

    assert_instance_of Mail::SMTP, method
    assert_equal ['smtp.example.com', 2525], method.settings.values_at(:address, :port)
  end

  test "BC-051 with a blank address the message keeps the host's delivery method, :test in test" do
    set(:address, '')

    assert_equal :test, ActionMailer::Base.delivery_method
    assert_instance_of Mail::TestMailer, SmtpProbeMailer.probe.message.delivery_method
  end

  test 'BC-051 smtp_setting returns the raw value, nil when absent' do
    assert_nil SmtpProbeMailer.new.from_setting

    set(:from, ' noreply@example.com ')
    assert_equal ' noreply@example.com ', SmtpProbeMailer.new.from_setting
  end
end
