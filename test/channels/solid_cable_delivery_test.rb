require "test_helper"
require "bcrypt"
require "minitest/mock"

# Action Cable on Solid Cable in the app's own database (#11, thecore ADR 0017 stage 2): the
# production section of the host cable.yml (the dummy app's is the documented one) delivers a
# broadcast to a subscriber whether it comes from the web process or from another process (the job
# worker), and an invalid save still reaches the client as "valid: false".
#
# Real commits are needed (the listener polls the table from its own connection, and the other
# process can only see committed rows), so this test cleans up after itself.
class SolidCableDeliveryTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  ROOM = "messages"
  WAIT = 5 # seconds

  setup do
    clean!
    @config = Rails.application.config_for("cable", env: "production")
    SolidCable.configure(**@config)
    @server = solid_cable_server
    @received = Queue.new
    subscribed = Queue.new
    @server.pubsub.subscribe(ROOM, ->(payload) { @received << ActiveSupport::JSON.decode(payload) }, -> { subscribed << true })
    assert subscribed.pop(timeout: WAIT), "subscription not confirmed"
  end

  teardown do
    @server&.pubsub&.shutdown
    SolidCable.reset_configuration!
    clean!
    ThecoreBackendCommons::ActivityLog.reset!
  end

  def clean!
    SolidCable::Message.delete_all
    PushSubscriber.delete_all
    User.delete_all
    ThecoreSettings::Setting.where(ns: "action_cable").delete_all
  end

  # Its own configuration: ActionCable.server's (the class-level one) stays on the test adapter.
  def solid_cable_server
    config = ActionCable::Server::Configuration.new
    config.cable = Hash[@config].deep_stringify_keys
    config.logger = Rails.logger
    ActionCable::Server::Base.new(config: config)
  end

  def next_message
    @received.pop(timeout: WAIT)
  end

  test "BC-044 the host cable.yml uses Solid Cable in production, in the app's own database" do
    assert_equal "solid_cable", @config[:adapter]
    assert_nil @config[:connects_to], "Solid Cable must use the app's own connection"
    assert_equal 0.1.seconds, SolidCable.polling_interval
    assert_equal 1.day, SolidCable.message_retention
    assert_instance_of ActionCable::SubscriptionAdapter::SolidCable, @server.pubsub
    assert_equal ActiveRecord::Base.connection_db_config, SolidCable::Message.connection_db_config
  end

  test "BC-044 a broadcast from the web process reaches the subscriber" do
    @server.broadcast(ROOM, { from: "web" })

    assert_equal({ "from" => "web" }, next_message)
  end

  test "BC-044 a broadcast from another process (the job worker) reaches the subscriber" do
    pid = fork do
      worker = solid_cable_server
      worker.broadcast(ROOM, { from: "worker", pid: Process.pid })
      worker.pubsub.shutdown # flushes the writer thread
      exit!(0)
    rescue Exception => e # rubocop:disable Lint/RescueException
      warn "#{e.class}: #{e.message}"
      exit!(1)
    end
    Process.wait(pid)
    assert $?.success?, "the worker-like process failed"

    assert_equal({ "from" => "worker", "pid" => pid }, next_message)
  end

  test "BC-021 an invalid save reaches the client as valid: false" do
    ThecoreSettings::Setting.create!(ns: "action_cable", key: "broadcast_record_changes", raw: "true")
    ThecoreBackendCommons::ActivityLog.reset!
    user = create_user(email: "cable@example.com")

    # A lambda: the server is a Rack app, and stub would call it.
    ActionCable.stub(:server, -> { @server }) do
      assert_not PushSubscriber.new(user: user, endpoint: "").save
    end

    message = next_message
    assert message, "no message reached the subscriber"
    assert_equal ["create", "PushSubscriber", false, false, ["Endpoint can't be blank"]],
                 message.values_at("action", "class", "success", "valid", "errors")
  end

  test "BC-045 messages older than one day are trimmed by Solid Cable itself, newer ones kept" do
    assert SolidCable.autotrim?
    old = SolidCable::Message.create!(channel: "old", payload: "{}", channel_hash: SolidCable::Message.channel_hash_for("old"),
                                      created_at: 25.hours.ago)
    fresh = SolidCable::Message.create!(channel: "fresh", payload: "{}", channel_hash: SolidCable::Message.channel_hash_for("fresh"),
                                        created_at: 23.hours.ago)

    SolidCable::TrimJob.perform_now

    assert_not SolidCable::Message.exists?(old.id)
    assert SolidCable::Message.exists?(fresh.id)
  end
end
