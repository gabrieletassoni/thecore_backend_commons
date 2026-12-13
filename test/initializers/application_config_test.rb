require "test_helper"
require "minitest/mock"
require "ostruct"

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
    Rails.stub(:application, OpenStruct.new(config: config)) { load INITIALIZER }
  end

  test "boots in a host without an asset pipeline" do
    assert_nothing_raised { boot_initializer(StandInConfig.new(without: [:assets])) }
  end

  test "puts the host's assets under RAILS_RELATIVE_URL_ROOT" do
    config = StandInConfig.new(without: [:assets])
    assets = OpenStruct.new
    config.define_singleton_method(:assets) { assets }
    previous = ENV["RAILS_RELATIVE_URL_ROOT"]
    ENV["RAILS_RELATIVE_URL_ROOT"] = "/mytask"
    boot_initializer(config)
    assert_equal "/mytask/assets", assets.prefix
  ensure
    ENV["RAILS_RELATIVE_URL_ROOT"] = previous
  end

  test "BC-073 mail goes through SMTP only in production" do
    mailer = OpenStruct.new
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
