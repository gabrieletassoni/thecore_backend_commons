require "test_helper"
require "bcrypt"

class PushMessageTest < ActiveSupport::TestCase
  def setup
    @user = create_user(email: "msg_test@example.com")
    @subscriber = PushSubscriber.subscribe_for(@user, endpoint: "https://example.com/push/msg1", p256dh: "key", auth: "auth")
  end

  test "BC-030 a message needs title, body and push_subscriber" do
    assert PushMessage.new(push_subscriber: @subscriber, title: "Hi", body: "Hello").valid?

    message = PushMessage.new
    assert_not message.valid?
    assert_includes message.errors.full_messages, "Title can't be blank"
    assert_includes message.errors.full_messages, "Body can't be blank"
    assert_includes message.errors.full_messages, "Push subscriber must exist"
  end

  test "BC-030 the sender is optional and not checked against users; message_type defaults to communication and is free" do
    message = PushMessage.create!(push_subscriber: @subscriber, title: "Hi", body: "Hello")
    assert_nil message.sender
    assert_equal "communication", message.message_type

    assert PushMessage.new(push_subscriber: @subscriber, title: "Hi", body: "Hello", sender_user_id: 999_999_999,
                           message_type: "anything at all").valid?
  end

  test "BC-030 destroying the subscriber destroys its messages" do
    PushMessage.create!(push_subscriber: @subscriber, title: "A", body: "First")
    assert_difference "PushMessage.count", -1 do
      @subscriber.destroy
    end
  end

  test "BC-030 destroying a user destroys their subscribers and messages, and keeps the messages they sent" do
    recipient = create_user
    recipient_subscriber = PushSubscriber.subscribe_for(recipient, endpoint: "https://example.com/push/recipient")
    sent = PushMessage.create!(push_subscriber: recipient_subscriber, title: "Hi", body: "Hello", sender: @user)
    own = PushMessage.create!(push_subscriber: @subscriber, title: "Mine", body: "Hello")

    @user.destroy!

    assert_not PushSubscriber.exists?(@subscriber.id)
    assert_not PushMessage.exists?(own.id)
    assert_nil sent.reload.sender_user_id
    assert_equal [sent], recipient_subscriber.push_messages.to_a
  end

  test "BC-032 only User gets push_subscribers and sent_push_messages, the latter nullified" do
    subscribers = User.reflect_on_association(:push_subscribers)
    sent = User.reflect_on_association(:sent_push_messages)

    assert_equal :destroy, subscribers.options[:dependent]
    assert_equal ["PushMessage", :sender_user_id, :nullify], [sent.class_name, sent.foreign_key.to_sym, sent.options[:dependent]]
    assert_nil PushSubscriber.reflect_on_association(:sent_push_messages)
  end

  # --- time-zone awareness (TimeZoneAware, issue #28) ---

  def set_server_time_zone(value)
    ThecoreSettings::Setting.where(ns: :main, key: :time_zone).destroy_all
    Settings.unload!
    Settings.ns(:main).time_zone = value if value
  end

  test "sent_at_record_tz, received_at_record_tz, and read_at_record_tz localize independently" do
    set_server_time_zone("Europe/Rome")
    now = Time.current
    msg = PushMessage.create!(
      push_subscriber: @subscriber, title: "Hi", body: "Hello",
      sent_at: now, received_at: now, read_at: now,
      sent_at_time_zone: "Europe/Rome",
      received_at_time_zone: "America/Santiago",
      read_at_time_zone: nil
    )

    assert_equal "Europe/Rome", msg.sent_at_record_tz.time_zone.name
    assert_equal "America/Santiago", msg.received_at_record_tz.time_zone.name
    assert_equal "Europe/Rome", msg.read_at_record_tz.time_zone.name # falls back to server zone
  end

  test "sent_at_server_tz localizes to the server zone regardless of the record's own zone" do
    set_server_time_zone("Europe/Rome")
    msg = PushMessage.create!(
      push_subscriber: @subscriber, title: "Hi", body: "Hello",
      sent_at: Time.current, sent_at_time_zone: "America/Santiago"
    )

    assert_equal "Europe/Rome", msg.sent_at_server_tz.time_zone.name
  end

  test "an invalid sent_at_time_zone is rejected on save" do
    msg = PushMessage.new(push_subscriber: @subscriber, title: "Hi", body: "Hello", sent_at_time_zone: "Not/AZone")

    assert_not msg.valid?
    assert_not_empty msg.errors[:sent_at_time_zone]
  end
end
