require "test_helper"
require "bcrypt"

# Record changes on the "messages" room (ActivityLogChannel), private ticket 6340: off unless the
# installation turns on action_cable.broadcast_record_changes, and the message never carries the
# record. PushSubscriber has BaseApplicationRecordConcern in production (eager load); with the test
# env's lazy loading it may not, so it gets the concern here exactly as production does.
class RecordChangeBroadcastTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  PushSubscriber.include(BaseApplicationRecordConcern) unless PushSubscriber.include?(BaseApplicationRecordConcern)

  ROOM = "messages"

  setup do
    ThecoreSettings::Setting.where(ns: "action_cable").delete_all
    ThecoreBackendCommons::ActivityLog.reset!
    @user = User.create!(email: "broadcast@example.com", encrypted_password: BCrypt::Password.create("password123"))
  end

  teardown do
    ThecoreBackendCommons::ActivityLog.reset!
  end

  def turn_on!(value = "true")
    ThecoreSettings::Setting.create!(ns: "action_cable", key: "broadcast_record_changes", raw: value)
    ThecoreBackendCommons::ActivityLog.reset!
  end

  def messages
    broadcasts(ROOM).map { |m| m.is_a?(String) ? ActiveSupport::JSON.decode(m) : m }
  end

  def subscribe!(endpoint = "https://push.example.com/1")
    PushSubscriber.subscribe_for(@user, endpoint: endpoint, p256dh: "p256dh-secret", auth: "auth-secret")
  end

  test "with the setting absent, saving and destroying a record broadcast nothing" do
    assert_no_broadcasts(ROOM) do
      subscriber = subscribe!
      subscriber.destroy!
    end
  end

  test "when turned on, a create says which record changed and how, without any attribute" do
    turn_on!

    subscriber = nil
    assert_broadcasts(ROOM, 1) { subscriber = subscribe! }

    message = messages.last
    assert_equal(
      { "topic" => "record", "action" => "create", "class" => "PushSubscriber", "id" => subscriber.id,
        "success" => true, "valid" => true, "errors" => [] },
      message
    )
    %w[https://push.example.com/1 p256dh-secret auth-secret].each do |value|
      assert_not_includes message.to_json, value
    end
  end

  test "when turned on, update and destroy are announced with their action" do
    subscriber = subscribe!
    turn_on!

    subscriber.update!(user_agent: "Firefox")
    subscriber.destroy!

    assert_equal %w[update destroy], messages.map { |m| m["action"] }
  end

  test "when turned on, a failed validation is announced with its errors and no values" do
    turn_on!
    invalid = PushSubscriber.new(user: @user, endpoint: "", p256dh: "p256dh-secret")

    assert_not invalid.save

    message = messages.last
    assert_equal "create", message["action"]
    assert_nil message["id"]
    assert_equal false, message["valid"]
    assert_equal false, message["success"]
    assert_equal ["Endpoint can't be blank"], message["errors"]
    assert_not message.key?("record")
    assert_not_includes message.to_json, "p256dh-secret"
  end

  test "when turned on, a failed update is announced as an update" do
    subscriber = subscribe!
    turn_on!

    assert_not subscriber.update(endpoint: "")

    assert_equal [["update", subscriber.id, false]], messages.map { |m| [m["action"], m["id"], m["valid"]] }
  end

  test "with the setting absent, an update and a failed validation broadcast nothing either" do
    subscriber = subscribe!

    assert_no_broadcasts(ROOM) do
      subscriber.update!(user_agent: "Firefox")
      assert_not subscriber.update(endpoint: "")
      assert_not PushSubscriber.new(user: @user, endpoint: "").save
    end
  end

  test "User and Role are never announced, even when turned on" do
    turn_on!

    assert_no_broadcasts(ROOM) do
      user = User.create!(email: "other@example.com", encrypted_password: BCrypt::Password.create("password123"))
      user.update!(email: "renamed@example.com")
      user.destroy!
    end
  end

  test "turning the setting on or off takes effect at once in the process that saved it" do
    assert_no_broadcasts(ROOM) { subscribe!("https://push.example.com/before") }

    setting = ThecoreSettings::Setting.create!(ns: "action_cable", key: "broadcast_record_changes", raw: "true")
    assert_broadcasts(ROOM, 1) { subscribe!("https://push.example.com/on") }

    setting.update!(raw: "false")
    assert_no_broadcasts(ROOM) { subscribe!("https://push.example.com/off") }
  end

  test "the setting is read once, not on every save" do
    settings_queries = []
    counter = ->(*, payload) { settings_queries << payload[:sql] if payload[:sql].include?("thecore_settings") }

    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      3.times { |i| subscribe!("https://push.example.com/#{i}") }
    end

    assert_equal 1, settings_queries.size
  end

  test "values other than true, 1, yes or on keep it off" do
    turn_on!("false")

    assert_no_broadcasts(ROOM) { subscribe! }
  end
end
