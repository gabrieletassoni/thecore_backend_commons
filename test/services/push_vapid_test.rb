# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# The VAPID settings of a dispatch (BC-033 subject, BC-042).
class PushVapidTest < ActiveSupport::TestCase
  include PushFixtures

  test 'BC-042 the VAPID keys are read at every dispatch, so new keys go to subscriptions made with the old ones' do
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'public_key', raw: 'old-public')
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'private_key', raw: 'old-private')
    used = []
    WebPush.stub(:payload_send, ->(**kwargs) { used << kwargs[:vapid].slice(:public_key, :private_key) }) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
      ThecoreSettings::Setting.find_by(ns: 'vapid', key: 'public_key').update!(raw: 'new-public')
      ThecoreSettings::Setting.find_by(ns: 'vapid', key: 'private_key').update!(raw: 'new-private')
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end

    assert_equal [{ public_key: 'old-public', private_key: 'old-private' },
                  { public_key: 'new-public', private_key: 'new-private' }], used
  end

  test 'BC-033 the VAPID subject is vapid.contact_email, else smtp.from, else admin@example.com' do
    assert_equal 'mailto:admin@example.com', subject_sent

    ThecoreSettings::Setting.create!(ns: 'smtp', key: 'from', raw: 'noreply@example.org')
    assert_equal 'mailto:noreply@example.org', subject_sent

    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'contact_email', raw: 'push@example.org')
    assert_equal 'mailto:push@example.org', subject_sent
  end

  private

  def subject_sent
    subject = nil
    WebPush.stub(:payload_send, ->(**kwargs) { subject = kwargs[:vapid][:subject] }) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end
    subject
  end
end
