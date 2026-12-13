require "test_helper"
require "minitest/mock"

# config/initializers/application_config.rb sets the host's asset prefix only when the host has an
# asset pipeline (Sprockets or Propshaft define config.assets): this gem declares none, the asset
# pipeline is the host's choice (host contract, thecore ADR 0014 kind C; thecore_generators#30).
class ApplicationConfigTest < ActiveSupport::TestCase
  INITIALIZER = File.expand_path("../../config/initializers/application_config.rb", __dir__)

  # Accepts every configuration call the initializer makes, except the ones it is built without.
  class StandInConfig
    def initialize(without: []) = @without = without.map(&:to_s)
    def method_missing(name, *_args, &_block) = @without.include?(name.to_s) ? super : self
    def respond_to_missing?(name, include_private = false) = !@without.include?(name.to_s) || super
  end

  def boot_initializer(config)
    Rails.stub(:application, Struct.new(:config).new(config)) { load INITIALIZER }
  end

  test "BC-070 boots in a host without an asset pipeline" do
    assert_nothing_raised { boot_initializer(StandInConfig.new(without: [:assets])) }
  end

  test "BC-070 puts the host's assets under RAILS_RELATIVE_URL_ROOT" do
    config = StandInConfig.new(without: [:assets])
    assets = Struct.new(:prefix).new
    config.define_singleton_method(:assets) { assets }
    previous = ENV["RAILS_RELATIVE_URL_ROOT"]
    ENV["RAILS_RELATIVE_URL_ROOT"] = "/mytask"
    boot_initializer(config)
    assert_equal "/mytask/assets", assets.prefix
  ensure
    ENV["RAILS_RELATIVE_URL_ROOT"] = previous
  end

  # Records what the initializer assigns on a stand-in config.
  class RecordingConfig < StandInConfig
    attr_reader :values

    def initialize(...)
      super
      @values = {}
    end

    def relative_url_root=(value)
      @values[:relative_url_root] = value
    end

    def routes_prefix=(value)
      @values[:routes_prefix] = value
    end

    def prefix=(value)
      @values[:assets_prefix] = value
    end
  end

  def with_relative_url_root(value)
    previous = ENV.fetch("RAILS_RELATIVE_URL_ROOT", nil)
    value.nil? ? ENV.delete("RAILS_RELATIVE_URL_ROOT") : ENV["RAILS_RELATIVE_URL_ROOT"] = value
    yield
  ensure
    ENV["RAILS_RELATIVE_URL_ROOT"] = previous
  end

  def booted_values(root)
    config = RecordingConfig.new
    with_relative_url_root(root) { boot_initializer(config) }
    config.values
  end

  test "BC-069 relative_url_root is / without RAILS_RELATIVE_URL_ROOT, else its value" do
    assert_equal "/", booted_values(nil)[:relative_url_root]
    assert_equal "/mytask", booted_values("/mytask")[:relative_url_root]
  end

  test "BC-070 the asset prefix is /assets without RAILS_RELATIVE_URL_ROOT, // squeezed" do
    assert_equal "/assets", booted_values(nil)[:assets_prefix]
    assert_equal "/app/assets", booted_values("/app/")[:assets_prefix]
  end

  test "BC-071 Active Storage's routes prefix is blank without RAILS_RELATIVE_URL_ROOT, else its value" do
    assert_equal "", booted_values(nil)[:routes_prefix]
    assert_equal "/app", booted_values("/app")[:routes_prefix]
  end

  test "BC-071 the booted app's blob routes have no prefix" do
    paths = Rails.application.routes.routes.map { |route| route.path.spec.to_s }.grep(/blobs/)

    assert_equal ["/blobs/redirect/:signed_id/*filename(.:format)", "/blobs/proxy/:signed_id/*filename(.:format)",
                  "/blobs/:signed_id/*filename(.:format)"], paths
  end

  test "BC-073 mail goes through SMTP only in production" do
    mailer = Struct.new(:delivery_method).new
    config = StandInConfig.new(without: %i[assets action_mailer])
    config.define_singleton_method(:action_mailer) { mailer }

    boot_initializer(config)
    assert_nil mailer.delivery_method

    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("production")) { boot_initializer(config) }
    assert_equal :smtp, mailer.delivery_method
  end

  test "BC-073 the test environment keeps the host's delivery method" do
    assert_equal :test, Rails.application.config.action_mailer.delivery_method
    assert_equal :test, ActionMailer::Base.delivery_method
  end
end
