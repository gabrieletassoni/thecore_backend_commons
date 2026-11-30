module ThecoreBackendCommons
  # Record-change notifications on the "messages" Action Cable room (ActivityLogChannel).
  #
  # Off unless the installation sets the ThecoreSettings value action_cable.broadcast_record_changes
  # to true (seeded "false"). When on, a message says which record changed and how it went, never
  # what it contains: clients that need the data read it through the REST API, where each user's
  # permissions apply. See docs/frontend/action-cable.md.
  module ActivityLog
    ROOM = "messages".freeze
    SETTING_NS = "action_cable".freeze
    SETTING_KEY = "broadcast_record_changes".freeze
    TRUE_VALUES = %w[true 1 yes on].freeze
    # The setting is read at most once per this many seconds per process, so a save never pays a
    # query for it. The process that saves the setting forgets the cached value at once (SettingHook);
    # every other process (web workers, Sidekiq) sees the change within this delay.
    CACHE_SECONDS = 60

    # Included into ThecoreSettings::Setting (config/initializers/activity_log.rb).
    module SettingHook
      extend ActiveSupport::Concern

      included do
        after_commit :forget_activity_log_setting, if: -> { ns.to_s == ActivityLog::SETTING_NS }
      end

      private

      def forget_activity_log_setting
        ActivityLog.reset!
      end
    end

    class << self
      def enabled?
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        cached = @cached
        return cached[:value] if cached && now < cached[:expires_at]

        value = read_setting
        @cached = { value: value, expires_at: now + CACHE_SECONDS }
        value
      end

      # Forgets the cached setting: the next enabled? reads it again.
      def reset!
        @cached = nil
      end

      # The only message the room carries for a record change: identity and outcome, no attributes.
      def message(record, action:, success:, valid:, errors:)
        {
          topic: :record,
          action: action,
          class: record.class.name,
          id: record.id,
          success: success,
          valid: valid,
          errors: errors,
        }
      end

      def broadcast(record, **outcome)
        return unless enabled?

        ActionCable.server.broadcast(ROOM, message(record, **outcome))
      end

      private

      def read_setting
        raw = ThecoreSettings::Setting.where(ns: SETTING_NS, key: SETTING_KEY).pick(:raw)
        TRUE_VALUES.include?(raw.to_s.strip.downcase)
      rescue ActiveRecord::ActiveRecordError
        false
      end
    end
  end
end
