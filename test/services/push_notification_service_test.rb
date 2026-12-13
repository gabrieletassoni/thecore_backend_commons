require "test_helper"
require "minitest/mock"

# Sending a Web Push (BC-033..BC-035, BC-037).
class PushNotificationServiceTest < ActiveSupport::TestCase
  include PushFixtures

  # Tracer bullet: dispatch with stubbed WebPush populates sent_at
  test "BC-033 dispatch sets sent_at on successful push" do
    WebPush.stub(:payload_send, nil) do
      result = ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
      assert_not_nil result.sent_at
    end
  end

  # dispatch returns the message object
  test "BC-033 dispatch returns the message" do
    WebPush.stub(:payload_send, nil) do
      result = ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
      assert_equal @message, result
    end
  end

  test "BC-033 payload includes id, sent_at, and type" do
    captured = nil
    stub_send = ->(**kwargs) { captured = JSON.parse(kwargs[:message]) }
    WebPush.stub(:payload_send, stub_send) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end
    assert_equal @message.id, captured["id"]
    assert_equal @message.created_at.iso8601, captured["sent_at"]
    assert_equal "communication", captured["type"]
  end

  test "BC-033 payload type reflects message_type field" do
    @message.update!(message_type: "message")
    captured = nil
    stub_send = ->(**kwargs) { captured = JSON.parse(kwargs[:message]) }
    WebPush.stub(:payload_send, stub_send) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end
    assert_equal "message", captured["type"]
  end

  # dispatch with ExpiredSubscription sets subscriber.expired_at
  test "BC-034 dispatch with ExpiredSubscription expires the subscriber" do
    expired_error = WebPush::ExpiredSubscription.new(double_response(410), "endpoint")
    WebPush.stub(:payload_send, ->(*_args, **_kwargs) { raise expired_error }) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
      assert_not_nil @subscriber.reload.expired_at
    end
  end

  # dispatch with InvalidSubscription expires the subscriber
  test "BC-034 dispatch with InvalidSubscription expires the subscriber" do
    invalid_error = WebPush::InvalidSubscription.new(double_response(404), "endpoint")
    WebPush.stub(:payload_send, ->(*_args, **_kwargs) { raise invalid_error }) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
      assert_not_nil @subscriber.reload.expired_at
    end
  end

  test "BC-034 an expired subscription leaves the message unsent and still prunes" do
    ThecoreSettings::Setting.create!(ns: "vapid", key: "max_messages_per_subscriber", raw: "1")
    PushMessage.create!(push_subscriber: @subscriber, title: "Newer", body: "Body")
    expired_error = WebPush::ExpiredSubscription.new(double_response(410), "endpoint")

    WebPush.stub(:payload_send, ->(**) { raise expired_error }) do
      ThecoreBackendCommons::PushNotificationService.dispatch(@subscriber, @message)
    end

    assert_not_nil @subscriber.reload.expired_at
    assert_equal 1, @subscriber.push_messages.count
    assert_not PushMessage.exists?(@message.id), "the oldest (the dispatched one) is pruned"
  end
end
