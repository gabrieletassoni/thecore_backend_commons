require "test_helper"
require "rails/generators/test_case"
require "generators/thecore_backend_commons/install/install_generator"

# `bin/rails generate thecore_backend_commons:install` writes the host's config/cable.yml (#11):
# Solid Cable in the app's own database in production, replacing whatever adapter (Redis) the host
# had, and in-process adapters in development and test.
class ThecoreBackendCommons::InstallGeneratorTest < Rails::Generators::TestCase
  tests ThecoreBackendCommons::Generators::InstallGenerator
  destination File.expand_path("../../tmp/generators", __dir__)
  setup :prepare_destination

  def cable_yml
    YAML.safe_load(File.read(File.join(destination_root, "config/cable.yml")))
  end

  test "BC-043 writes config/cable.yml: Solid Cable in production, async in development, test in test" do
    run_generator

    assert_equal(
      {
        "development" => { "adapter" => "async" },
        "test" => { "adapter" => "test" },
        "production" => { "adapter" => "solid_cable", "polling_interval" => "0.1.seconds", "message_retention" => "1.day" },
      },
      cable_yml
    )
  end

  test "BC-043 replaces a host's Redis cable.yml" do
    FileUtils.mkdir_p(File.join(destination_root, "config"))
    File.write(File.join(destination_root, "config/cable.yml"), <<~YAML)
      redis: &redis
        adapter: redis
        url: <%= ENV.fetch("REDIS_URL") { "redis://db:6379/1" } %>

      production: *redis
      development: *redis
      test: *redis
    YAML

    run_generator

    content = File.read(File.join(destination_root, "config/cable.yml"))
    assert_not_includes content, "redis"
    assert_equal "solid_cable", cable_yml.dig("production", "adapter")
  end

  test "BC-043 the written file is the one the dummy app runs on" do
    run_generator

    dummy = YAML.safe_load(File.read(File.expand_path("../dummy/config/cable.yml", __dir__)))
    assert_equal dummy, cable_yml
  end
end
