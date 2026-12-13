# frozen_string_literal: true

require "test_helper"

# Web Push subscribers (BC-028, BC-029).
class PushSubscriberTest < ActiveSupport::TestCase
  setup do
    @user = create_user(email: "test@example.com")
  end

  test "BC-028 subscribe_for creates a row with the given values and no expiry" do
    sub = PushSubscriber.subscribe_for(@user, endpoint: "https://e/1", p256dh: "k", auth: "a", user_agent: "ua")

    assert sub.persisted?
    assert_equal [@user.id, "https://e/1", "k", "a", "ua", nil],
                 [sub.user_id, sub.endpoint, sub.p256dh, sub.auth, sub.user_agent, sub.expired_at]
  end

  test "BC-028 the same endpoint updates the same row, for the caller, clearing omitted values and the expiry" do
    first = PushSubscriber.subscribe_for(@user, endpoint: "https://e/1", p256dh: "k", auth: "a", user_agent: "ua")
    first.expire!
    other = create_user

    again = PushSubscriber.subscribe_for(other, endpoint: "https://e/1", p256dh: "k2")

    assert_equal first.id, again.id
    assert_equal 1, PushSubscriber.where(endpoint: "https://e/1").count
    assert_equal [other.id, "k2", nil, nil, nil],
                 [again.user_id, again.p256dh, again.auth, again.user_agent, again.expired_at]
  end

  test "BC-028 a blank endpoint or a nil user raises, and endpoints are unique" do
    blank = assert_raises(ActiveRecord::RecordInvalid) { PushSubscriber.subscribe_for(@user, endpoint: "") }
    assert_includes blank.record.errors.full_messages, "Endpoint can't be blank"

    no_user = assert_raises(ActiveRecord::RecordInvalid) { PushSubscriber.subscribe_for(nil, endpoint: "https://e/2") }
    assert_includes no_user.record.errors.full_messages, "User must exist"

    PushSubscriber.subscribe_for(@user, endpoint: "https://e/3")
    duplicate = PushSubscriber.new(user: @user, endpoint: "https://e/3")
    assert_not duplicate.valid?
    assert_includes duplicate.errors.full_messages, "Endpoint has already been taken"
    assert PushSubscriber.connection.index_exists?(:push_subscribers, :endpoint, unique: true)
  end

  test "BC-029 active returns the subscribers without expired_at, expire! sets it to now" do
    active = PushSubscriber.subscribe_for(@user, endpoint: "https://e/1")
    expired = PushSubscriber.subscribe_for(@user, endpoint: "https://e/2")

    freeze_time do
      expired.expire!
      assert_equal Time.current, expired.reload.expired_at
    end
    assert_equal [active], PushSubscriber.active.to_a
  end
end
