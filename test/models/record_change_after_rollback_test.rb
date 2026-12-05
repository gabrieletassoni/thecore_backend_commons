require "test_helper"
require "bcrypt"
require "minitest/mock"

# The "valid: false" message of an invalid save (#11). With Solid Cable a broadcast is a row in the
# app's own database: a message sent from inside the save's transaction would share its fate, and
# the save of an invalid record always ends in a ROLLBACK. So the message must leave only once the
# transaction around the save is over, whichever way it ends, and only once.
#
# Real transactions are needed (a transactional test wraps everything in one that never ends), so
# this test commits and cleans up after itself.
class RecordChangeAfterRollbackTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  ROOM = "messages"

  setup do
    clean!
    ThecoreSettings::Setting.create!(ns: "action_cable", key: "broadcast_record_changes", raw: "true")
    ThecoreBackendCommons::ActivityLog.reset!
    @user = User.create!(email: "rollback@example.com", encrypted_password: BCrypt::Password.create("password123"))
    @sent = []
  end

  teardown do
    clean!
    ThecoreBackendCommons::ActivityLog.reset!
  end

  def clean!
    PushSubscriber.delete_all
    User.delete_all
    ThecoreSettings::Setting.where(ns: "action_cable").delete_all
  end

  # Records each message on the room together with whether a transaction was still open when it left.
  def capture(&)
    recorder = lambda do |room, message|
      @sent << { room: room, message: ActiveSupport::JSON.decode(message.to_json), in_transaction: ActiveRecord::Base.connection.transaction_open? }
    end
    ActionCable.server.stub(:broadcast, recorder, &)
  end

  def invalid_subscriber
    PushSubscriber.new(user: @user, endpoint: "", p256dh: "p256dh-secret")
  end

  test "an invalid save announces valid: false once, after its transaction is rolled back" do
    capture { assert_not invalid_subscriber.save }

    assert_equal 1, @sent.size, @sent.inspect
    sent = @sent.first
    assert_equal ROOM, sent[:room]
    assert_equal false, sent[:in_transaction], "sent from inside the rolled-back transaction"
    assert_equal(
      { "topic" => "record", "action" => "create", "class" => "PushSubscriber", "id" => nil,
        "success" => false, "valid" => false, "errors" => ["Endpoint can't be blank"] },
      sent[:message]
    )
  end

  test "an invalid update announces valid: false once, as an update, after the rollback" do
    subscriber = PushSubscriber.subscribe_for(@user, endpoint: "https://push.example.com/1", p256dh: "k", auth: "a")
    capture { assert_not subscriber.update(endpoint: "") }

    assert_equal [["update", subscriber.id, false, false, false]],
                 @sent.map { |s| [s[:message]["action"], s[:message]["id"], s[:message]["valid"], s[:message]["success"], s[:in_transaction]] }
  end

  test "an invalid save inside an outer transaction that commits announces valid: false after the commit" do
    capture do
      PushSubscriber.transaction do
        assert_not invalid_subscriber.save
        assert_empty @sent, "sent before the outer transaction ended"
      end
    end

    assert_equal [[false, false]], @sent.map { |s| [s[:message]["valid"], s[:in_transaction]] }
  end

  test "an invalid save inside an outer transaction that rolls back announces valid: false after the rollback" do
    capture do
      PushSubscriber.transaction do
        assert_not invalid_subscriber.save
        raise ActiveRecord::Rollback
      end
    end

    assert_equal [[false, false]], @sent.map { |s| [s[:message]["valid"], s[:in_transaction]] }
  end

  test "a save rolled back for another reason still announces success: false, valid: true" do
    capture do
      PushSubscriber.transaction do
        PushSubscriber.subscribe_for(@user, endpoint: "https://push.example.com/2", p256dh: "k", auth: "a")
        raise ActiveRecord::Rollback
      end
    end

    assert_equal [["create", false, true, false]],
                 @sent.map { |s| [s[:message]["action"], s[:message]["success"], s[:message]["valid"], s[:in_transaction]] }
  end
end
