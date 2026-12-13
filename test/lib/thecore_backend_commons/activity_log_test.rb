# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# BC-017: which values of action_cable.broadcast_record_changes turn record-change messages on.
module ThecoreBackendCommons
  class ActivityLogTest < ActiveSupport::TestCase
    setup do
      ThecoreSettings::Setting.where(ns: 'action_cable').delete_all
      ActivityLog.reset!
    end

    teardown { ActivityLog.reset! }

    def enabled_with?(raw)
      ThecoreSettings::Setting.where(ns: 'action_cable').delete_all
      ThecoreSettings::Setting.create!(ns: 'action_cable', key: 'broadcast_record_changes', raw: raw) unless raw.nil?
      ActivityLog.reset!
      ActivityLog.enabled?
    end

    test 'BC-017 true, TRUE, yes with spaces, on and 1 turn it on' do
      ['true', 'TRUE', ' yes ', 'on', '1'].each do |raw|
        assert enabled_with?(raw), raw.inspect
      end
    end

    test 'BC-017 t, y, enabled, blank, false and no row keep it off' do
      ['t', 'y', 'enabled', '', 'false', nil].each do |raw|
        assert_equal false, enabled_with?(raw), raw.inspect
      end
    end

    test 'BC-017 a database error while reading it keeps it off' do
      ThecoreSettings::Setting.stub(:where, ->(*) { raise ActiveRecord::StatementInvalid, 'boom' }) do
        assert_equal false, ActivityLog.enabled?
      end
    end
  end
end
