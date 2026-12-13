require "test_helper"
require "bcrypt"
require "minitest/mock"

class PushDispatchJobTest < ActiveJob::TestCase
  def setup
    @user = create_user(email: "dispatch_job@example.com")
    @subscriber = PushSubscriber.subscribe_for(@user, endpoint: "https://push.example.com/job-test", p256dh: "key", auth: "auth")
    @message = @subscriber.push_messages.create!(title: "Job Test", body: "Body")
  end

  def teardown
    PushMessage.delete_all
    PushSubscriber.delete_all
    User.delete_all
  end

  test "BC-038 calls PushNotificationService.dispatch with the subscriber and message" do
    dispatched = []
    ThecoreBackendCommons::PushNotificationService.stub(:dispatch, lambda { |sub, msg|
      dispatched << [sub.id, msg.id]
      msg.update!(sent_at: Time.current)
    }) do
      PushDispatchJob.new.perform(@message.id)
    end
    assert_equal [[@subscriber.id, @message.id]], dispatched
  end

  test "BC-038 does nothing when message is not found" do
    assert_nothing_raised do
      PushDispatchJob.new.perform(0)
    end
  end

  test "BC-038 queues on the queue the Solid Queue worker polls, notset_default without COMPOSE_PROJECT_NAME" do
    previous = ENV["COMPOSE_PROJECT_NAME"]
    ENV["COMPOSE_PROJECT_NAME"] = "acme"
    assert_equal "acme_default", PushDispatchJob.new.queue_name
    ENV.delete("COMPOSE_PROJECT_NAME")
    assert_equal "notset_default", PushDispatchJob.new.queue_name
  ensure
    ENV["COMPOSE_PROJECT_NAME"] = previous
  end

  test "BC-035 the job raises when the message is still unsent and the subscriber not expired" do
    WebPush.stub(:payload_send, ->(**) { raise Errno::ECONNREFUSED }) do
      error = assert_raises(PushDispatchJob::NotDelivered) { PushDispatchJob.perform_now(@message.id) }
      assert_includes error.message, "PushMessage##{@message.id}"
    end
  end

  test "BC-035 the job does not raise for a sent message or an expired subscriber" do
    WebPush.stub(:payload_send, nil) do
      assert_nothing_raised { PushDispatchJob.perform_now(@message.id) }
    end
    assert_not_nil @message.reload.sent_at

    other = @subscriber.push_messages.create!(title: "Expired", body: "Body")
    @subscriber.expire!
    WebPush.stub(:payload_send, ->(**) { raise Errno::ECONNREFUSED }) do
      assert_nothing_raised { PushDispatchJob.perform_now(other.id) }
    end
  end
end
