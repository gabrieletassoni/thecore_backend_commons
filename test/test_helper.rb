# Configure Rails Environment
ENV["RAILS_ENV"] = "test"
# thecore_background_jobs' first-boot Redis import runs at boot whenever REDIS_URL is set, and the
# devcontainer points it at the host's development Redis: the suite never sees it (no Redis on the
# ATOM CI line).
ENV.delete("REDIS_URL")
# Rails.application.secret_key_base (which signs the WebSocket JWT) comes from SECRET_KEY_BASE: CI has
# none, so a run without it gets a throwaway one, as the host apps' CI does.
require "securerandom"
ENV["SECRET_KEY_BASE"] ||= SecureRandom.hex(64)

require_relative "../test/dummy/config/environment"
# PostgreSQL only. The test database (THECORE_BACKEND_COMMONS_TEST_DB) is created when missing and
# migrated with every migration the app sees, as a host's is: this engine's, those of the engines
# it depends on (thecore_auth_commons' users and roles, thecore_settings, thecore_background_jobs)
# and the Dummy app's own (Active Storage, Action Text). No schema.rb: each run builds it from the
# migrations (BC-078). A database left by the schema.rb era (a users table that no migration created)
# is purged first.
ActiveRecord::Migration.verbose = false
begin
  ActiveRecord::Base.with_connection(&:verify!)
rescue ActiveRecord::NoDatabaseError
  ActiveRecord::Tasks::DatabaseTasks.create(ActiveRecord::Base.connection_db_config)
end
ActiveRecord::Base.with_connection do |connection|
  if connection.table_exists?(:users) && connection.pool.schema_migration.versions.exclude?("20160208110805")
    ActiveRecord::Tasks::DatabaseTasks.purge(ActiveRecord::Base.connection_db_config)
  end
end
ActiveRecord::MigrationContext.new(Rails.application.paths["db/migrate"].to_a).migrate

require "rails/test_help"
require_relative "support/junit_report"
require_relative "support/users"
require_relative "support/cable_connection"
require_relative "support/cable_origin_helper"
require_relative "support/push_fixtures"

# Load fixtures from the engine
if ActiveSupport::TestCase.respond_to?(:fixture_path=)
  ActiveSupport::TestCase.fixture_path = File.expand_path("fixtures", __dir__)
  ActionDispatch::IntegrationTest.fixture_path = ActiveSupport::TestCase.fixture_path
  ActiveSupport::TestCase.file_fixture_path = ActiveSupport::TestCase.fixture_path + "/files"
  ActiveSupport::TestCase.fixtures :all
end
