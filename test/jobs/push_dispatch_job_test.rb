require "test_helper"
require "bcrypt"
require "minitest/mock"

class PushDispatchJobTest < ActiveJob::TestCase
  def setup
    @user = User.create!(email: "dispatch_job@example.com", encrypted_password: BCrypt::Password.create("password"))
    @subscriber = PushSubscriber.subscribe_for(@user, endpoint: "https://push.example.com/job-test", p256dh: "key", auth: "auth")
    @message = @subscriber.push_messages.create!(title: "Job Test", body: "Body")
  end

  def teardown
    PushMessage.delete_all
    PushSubscriber.delete_all
    User.delete_all
  end

  test "calls PushNotificationService.dispatch with the subscriber and message" do
    dispatched = []
    ThecoreBackendCommons::PushNotificationService.stub(:dispatch, ->(sub, msg) { dispatched << [sub.id, msg.id] }) do
      PushDispatchJob.new.perform(@message.id)
    end
    assert_equal [[@subscriber.id, @message.id]], dispatched
  end

  test "does nothing when message is not found" do
    assert_nothing_raised do
      PushDispatchJob.new.perform(0)
    end
  end

  test "queues on the queue the Solid Queue worker polls, notset_default without COMPOSE_PROJECT_NAME" do
    previous = ENV["COMPOSE_PROJECT_NAME"]
    ENV["COMPOSE_PROJECT_NAME"] = "imas"
    assert_equal "imas_default", PushDispatchJob.new.queue_name
    ENV.delete("COMPOSE_PROJECT_NAME")
    assert_equal "notset_default", PushDispatchJob.new.queue_name
  ensure
    ENV["COMPOSE_PROJECT_NAME"] = previous
  end
end
