require "test_helper"
require "bcrypt"
require "minitest/mock"

# A record-change message that cannot be sent (Action Cable adapter missing, Redis down, …) must never
# fail the save, destroy or validation that triggered it: the change is already committed by then
# (GitHub #6). PushSubscriber gets BaseApplicationRecordConcern as in production (see
# record_change_broadcast_test.rb).
class RecordChangeBroadcastFailureTest < ActiveSupport::TestCase
  PushSubscriber.include(BaseApplicationRecordConcern) unless PushSubscriber.include?(BaseApplicationRecordConcern)

  # Stands for whatever the Action Cable adapter raises (Redis::CannotConnectError, a Gem::LoadError
  # for the adapter, …): this gem does not depend on redis.
  class BrokenCable < StandardError; end

  BROKEN = ->(*) { raise BrokenCable, "redis down" }

  setup do
    ThecoreSettings::Setting.where(ns: "action_cable").delete_all
    ThecoreSettings::Setting.create!(ns: "action_cable", key: "broadcast_record_changes", raw: "true")
    ThecoreBackendCommons::ActivityLog.reset!
    @user = User.create!(email: "broken-cable@example.com", encrypted_password: BCrypt::Password.create("password123"))
  end

  teardown do
    ThecoreBackendCommons::ActivityLog.reset!
  end

  def with_broken_cable(&)
    ActionCable.server.stub(:broadcast, BROKEN, &)
  end

  def new_subscriber(endpoint = "https://push.example.com/broken")
    PushSubscriber.new(user: @user, endpoint: endpoint)
  end

  test "create, update and destroy succeed and are committed when the message cannot be sent" do
    subscriber = new_subscriber

    with_broken_cable do
      subscriber.save!
      subscriber.update!(user_agent: "Firefox")
      assert_equal "Firefox", PushSubscriber.find(subscriber.id).user_agent

      subscriber.destroy!
    end

    assert_not PushSubscriber.exists?(subscriber.id)
  end

  test "a failed validation still returns false with its errors when the message cannot be sent" do
    invalid = new_subscriber("")

    with_broken_cable { assert_not invalid.save }

    assert_equal ["Endpoint can't be blank"], invalid.errors.full_messages
  end

  test "a rolled-back transaction does not raise when the message cannot be sent" do
    subscriber = new_subscriber

    with_broken_cable do
      PushSubscriber.transaction(requires_new: true) do
        subscriber.save!
        raise ActiveRecord::Rollback
      end
    end

    assert_not PushSubscriber.exists?(endpoint: "https://push.example.com/broken")
  end

  test "each message that cannot be sent is logged once at error level and reported as handled" do
    log = StringIO.new
    saved_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    subscriber = new_subscriber

    report = assert_error_reported(BrokenCable) { with_broken_cable { subscriber.save! } }

    assert report.handled?
    assert_equal({ model: "PushSubscriber", id: subscriber.id }, report.context.slice(:model, :id))
    error_lines = log.string.lines.grep(/record-change message not sent/)
    assert_equal 1, error_lines.size
    assert_includes error_lines.first, "PushSubscriber##{subscriber.id}"
    assert_includes error_lines.first, "BrokenCable"
  ensure
    Rails.logger = saved_logger
  end
end
