# frozen_string_literal: true

require 'test_helper'

class QuietRecordProbe < ApplicationRecord
  self.table_name = 'push_subscribers'
  self.broadcast_record_changes = false
  belongs_to :user
end

class QuietRecordProbeChild < QuietRecordProbe; end

class AdminUserProbe < User; end

# BC-024: a class-level switch turns record-change messages off for a model and its subclasses;
# User and Role have it off (#22).
class RecordChangeSwitchTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  ROOM = 'messages'

  setup do
    ThecoreSettings::Setting.where(ns: 'action_cable').delete_all
    ThecoreSettings::Setting.create!(ns: 'action_cable', key: 'broadcast_record_changes', raw: 'true')
    ThecoreBackendCommons::ActivityLog.reset!
    @user = create_user
  end

  teardown { ThecoreBackendCommons::ActivityLog.reset! }

  test 'BC-024 every model announces by default' do
    assert PushSubscriber.broadcast_record_changes
    assert_broadcasts(ROOM, 1) { PushSubscriber.create!(user: @user, endpoint: 'https://push.example.com/on') }
  end

  test 'BC-024 User, Role and a subclass of User are off and never announced' do
    assert_equal [false, false, false], [User, Role, AdminUserProbe].map(&:broadcast_record_changes)

    assert_no_broadcasts(ROOM) do
      user = create_user
      user.update!(email: "renamed-#{SecureRandom.hex(4)}@example.com")
      user.destroy!
      Role.create!(name: "probe-#{SecureRandom.hex(4)}").destroy!
      AdminUserProbe.create!(email: "admin-probe-#{SecureRandom.hex(4)}@example.com", password: TestUsers::PASSWORD,
                             password_confirmation: TestUsers::PASSWORD)
    end
  end

  test 'BC-024 a model that sets the switch off is not announced, nor its subclasses' do
    assert_no_broadcasts(ROOM) do
      QuietRecordProbe.create!(user: @user, endpoint: 'https://push.example.com/quiet').destroy!
      QuietRecordProbeChild.create!(user: @user, endpoint: 'https://push.example.com/quiet-child')
    end
  end
end
