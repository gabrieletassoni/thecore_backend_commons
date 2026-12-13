# frozen_string_literal: true

require 'test_helper'

# BC-078: the engine's migrations run from the gem, with versions unique across the host.
class EngineMigrationsTest < ActiveSupport::TestCase
  ENGINE_MIGRATIONS = File.expand_path('../../db/migrate', __dir__)

  test "BC-078 the engine's db/migrate is one of the app's migration paths" do
    assert_includes Rails.application.paths['db/migrate'].to_a, ENGINE_MIGRATIONS
  end

  test "BC-078 every engine migration has run here and its version is unique among the app's migrations" do
    versions = Rails.application.paths['db/migrate'].to_a.flat_map { |dir| Dir[File.join(dir, '*.rb')] }
                                                    .map { |file| File.basename(file)[/\A\d+/] }
    engine = Dir[File.join(ENGINE_MIGRATIONS, '*.rb')].map { |file| File.basename(file)[/\A\d+/] }

    assert_includes engine, '20260908000010'
    assert_includes engine, '20261213000001'
    engine.each { |version| assert_equal 1, versions.count(version), version }
    assert_empty engine - ActiveRecord::Base.connection.pool.schema_migration.versions
  end
end
