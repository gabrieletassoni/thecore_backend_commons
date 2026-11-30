require "test_helper"

# The "messages" room is open only when the installation turns record-change broadcasting on
# (ThecoreBackendCommons::ActivityLog, private ticket 6340); a client's own message is answered to that
# client only, never to the room.
class ActivityLogChannelTest < ActionCable::Channel::TestCase
  setup do
    ThecoreSettings::Setting.where(ns: "action_cable").delete_all
    ThecoreBackendCommons::ActivityLog.reset!
    stub_connection
  end

  teardown do
    ThecoreBackendCommons::ActivityLog.reset!
  end

  def turn_on!
    ThecoreSettings::Setting.create!(ns: "action_cable", key: "broadcast_record_changes", raw: "true")
    ThecoreBackendCommons::ActivityLog.reset!
  end

  test "with broadcasting off the subscription is rejected" do
    subscribe

    assert subscription.rejected?
    assert_no_streams
  end

  test "with broadcasting on the subscription streams the messages room" do
    turn_on!

    subscribe

    assert subscription.confirmed?
    assert_has_stream "messages"
  end

  test "a client's subscriptions message is answered to that client only" do
    turn_on!
    subscribe

    assert_no_broadcasts("messages") do
      perform :receive, "namespace" => "subscriptions", "message" => "hello", "topic" => "ping"
    end

    assert_equal(
      { "message" => "ActionCable is connected and received: hello", "topic" => "ping" },
      transmissions.last
    )
  end
end
