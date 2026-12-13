# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# BC-040: every Web Push attempt is also delivered on the subscriber's Action Cable stream, with the
# Web Push payload (#25).
class PushStreamTest < ActiveSupport::TestCase
  include PushFixtures
  include ActionCable::TestHelper

  def stream
    "push_notifications_subscriber_#{@subscriber.id}"
  end

  def payload
    { id: @message.id, title: 'Test Title', body: 'Test Body', sent_at: @message.created_at.iso8601,
      type: 'communication', url: 'https://example.com', icon: '/icon.png' }
  end

  test "BC-040 a successful push delivers the Web Push payload on the subscriber's stream" do
    WebPush.stub(:payload_send, nil) do
      assert_broadcast_on(stream, payload) do
        ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
      end
    end
  end

  test 'BC-040 a failed or expired push is delivered on the stream too, nil keys dropped' do
    @message.update!(url: nil, icon: nil)
    expected = payload.except(:url, :icon)

    WebPush.stub(:payload_send, ->(**) { raise Errno::ECONNREFUSED }) do
      assert_broadcast_on(stream, expected) { ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message) }
    end

    expired = WebPush::ExpiredSubscription.new(double_response(410), 'endpoint')
    WebPush.stub(:payload_send, ->(**) { raise expired }) do
      assert_broadcast_on(stream, expected) { ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message) }
    end
  end

  test 'BC-040 an already expired subscriber gets nothing on the stream' do
    @subscriber.expire!

    assert_no_broadcasts(stream) { ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message) }
  end

  test "BC-040 Action Cable's own broadcast_to is no longer overridden" do
    assert_not PushNotificationChannel.singleton_class.method_defined?(:broadcast_to, false)
    assert_equal ActionCable::Channel::Base.method(:broadcast_to).owner,
                 PushNotificationChannel.method(:broadcast_to).owner
  end
end
