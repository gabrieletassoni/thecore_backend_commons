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

  test "BC-016 with broadcasting off the subscription is rejected" do
    subscribe

    assert subscription.rejected?
    assert_no_streams
  end

  test "BC-025 with broadcasting on the subscription streams the messages room" do
    turn_on!

    subscribe

    assert subscription.confirmed?
    assert_has_stream "messages"
  end

  test "BC-026 a client's subscriptions message is answered to that client only" do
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

  test "BC-025 any connection receives every message broadcast to the room, record changes or not" do
    turn_on!
    stub_connection(current_user: nil)
    subscribe

    assert_has_stream "messages"
    assert_broadcasts("messages", 2) do
      ActionCable.server.broadcast("messages", { topic: :record, action: :create, class: "X", id: 1 })
      ActionCable.server.broadcast("messages", { topic: :other })
    end
  end

  test "BC-026 a blank topic is answered as general, another namespace gets no answer" do
    turn_on!
    subscribe

    perform :receive, "namespace" => "subscriptions", "message" => "ping"
    assert_equal({ "message" => "ActionCable is connected and received: ping", "topic" => "general" },
                 transmissions.last)

    count = transmissions.size
    perform :receive, "namespace" => "other", "message" => "ping"
    assert_equal count, transmissions.size
  end

  test "BC-027 the room is this gem's alone: only messages is streamed, only ActivityLog writes there" do
    turn_on!
    subscribe

    assert_equal ["messages"], subscription.streams
    writers = Dir[File.expand_path("../../{app,lib,config}/**/*.rb", __dir__)].select do |file|
      File.read(file).match?(/broadcast\(\s*(ROOM|ActivityLog::ROOM|["']messages["'])/)
    end
    assert_equal [File.expand_path("../../lib/thecore_backend_commons/activity_log.rb", __dir__)], writers
  end
end
