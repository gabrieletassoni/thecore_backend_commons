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
end
