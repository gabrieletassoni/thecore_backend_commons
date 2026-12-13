# frozen_string_literal: true

require "test_helper"

# BC-039: who may listen to a push subscriber's stream.
class PushNotificationChannelTest < ActionCable::Channel::TestCase
  tests PushNotificationChannel

  setup do
    @user = create_user(email: "push_test@example.com")
    @other_user = create_user(email: "other@example.com")
    @subscriber = PushSubscriber.subscribe_for(@user, endpoint: "https://example.com/push/1", p256dh: "key1", auth: "auth1")
    @other_subscriber = PushSubscriber.subscribe_for(@other_user, endpoint: "https://example.com/push/2")
    stub_connection current_user: @user
  end

  def stream(subscriber) = "push_notifications_subscriber_#{subscriber.id}"

  test "BC-039 subscriber_id of the user's own active subscriber streams it" do
    subscribe subscriber_id: @subscriber.id

    assert subscription.confirmed?
    assert_has_stream stream(@subscriber)
  end

  test "BC-039 subscriber_id of another user's, an expired or a missing subscriber is confirmed with no stream" do
    expired = PushSubscriber.subscribe_for(@user, endpoint: "https://example.com/push/expired").tap(&:expire!)

    [@other_subscriber.id, expired.id, 0].each do |id|
      subscribe subscriber_id: id
      assert subscription.confirmed?
      assert_no_streams
    end
  end

  test "BC-039 the user's own user_id streams every active subscriber they have" do
    second = PushSubscriber.subscribe_for(@user, endpoint: "https://example.com/push/3")
    expired = PushSubscriber.subscribe_for(@user, endpoint: "https://example.com/push/4").tap(&:expire!)

    subscribe user_id: @user.id

    assert_has_stream stream(@subscriber)
    assert_has_stream stream(second)
    assert_not_includes subscription.streams, stream(expired)
  end

  test "BC-039 user_id is compared as a string: another user's id or the id with a suffix streams nothing" do
    ["#{@user.id}abc", @other_user.id, " #{@user.id}"].each do |user_id|
      subscribe user_id: user_id
      assert subscription.confirmed?
      assert_no_streams
    end

    subscribe user_id: @user.id.to_s
    assert_has_stream stream(@subscriber)
  end

  test "BC-039 with both parameters subscriber_id decides; with neither, no stream" do
    subscribe subscriber_id: @other_subscriber.id, user_id: @user.id
    assert_no_streams

    subscribe
    assert subscription.confirmed?
    assert_no_streams
  end
end
