# frozen_string_literal: true

require 'test_helper'

# The engine's db/seeds.rb, as thecore:db:seed runs it on a host.
class SeedsTest < ActiveSupport::TestCase
  SEEDS = File.expand_path('../../db/seeds.rb', __dir__)

  def run_seeds
    capture_io { load SEEDS }.first
  end

  def raw(namespace, key)
    ThecoreSettings::Setting.where(ns: namespace, key: key).pick(:raw)
  end

  test "BC-016 record-change messages are seeded off, and an admin's true survives a reseed" do
    ThecoreSettings::Setting.where(ns: 'action_cable').delete_all
    run_seeds
    assert_equal 'false', raw('action_cable', 'broadcast_record_changes')

    ThecoreSettings::Setting.find_by(ns: 'action_cable', key: 'broadcast_record_changes').update!(raw: 'true')
    run_seeds
    assert_equal 'true', raw('action_cable', 'broadcast_record_changes')
  end
end
