# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# Old messages of a subscriber are pruned after each dispatch (BC-036).
class PushPruningTest < ActiveSupport::TestCase
  include PushFixtures

  # Pruning: when subscriber has more messages than limit, oldest are removed
  test 'BC-036 pruning removes oldest messages when over limit' do
    # Set limit to 3 via ThecoreSettings
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'max_messages_per_subscriber', raw: '3')

    # Create 4 more messages (1 from setup + 4 = 5 total)
    4.times do |i|
      PushMessage.create!(push_subscriber: @subscriber, title: "Msg #{i}", body: "Body #{i}")
    end
    assert_equal 5, @subscriber.push_messages.count

    WebPush.stub(:payload_send, nil) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end

    assert_equal 3, @subscriber.push_messages.count
  end

  # Pruning does not delete messages when under limit
  test 'BC-036 pruning keeps messages when under limit' do
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'max_messages_per_subscriber', raw: '10')

    WebPush.stub(:payload_send, nil) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end

    # 1 message from setup, none deleted
    assert_equal 1, @subscriber.push_messages.count
  end

  test 'BC-036 a limit of 2 with four messages leaves the two newest' do
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'max_messages_per_subscriber', raw: '2')
    newer = Array.new(3) do |i|
      PushMessage.create!(push_subscriber: @subscriber, title: "M#{i}", body: 'B', created_at: (i + 1).minutes.from_now)
    end

    WebPush.stub(:payload_send, nil) { ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message) }

    assert_equal newer.last(2).map(&:id).sort, @subscriber.push_messages.pluck(:id).sort
  end

  test 'BC-036 no row, blank, non-numeric or below 1 means the default 500' do
    [nil, '', 'abc', '0', '-3'].each do |raw|
      ThecoreSettings::Setting.where(ns: 'vapid', key: 'max_messages_per_subscriber').delete_all
      ThecoreSettings::Setting.create!(ns: 'vapid', key: 'max_messages_per_subscriber', raw: raw) unless raw.nil?

      WebPush.stub(:payload_send, nil) { ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message) }

      assert PushMessage.exists?(@message.id), "#{raw.inspect} deleted the message"
    end
  end
end
