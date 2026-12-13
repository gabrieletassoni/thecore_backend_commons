module TimeZoneAware
  extend ActiveSupport::Concern

  class_methods do
    # Declares that +field+ (an existing UTC datetime column) is time-zone aware:
    # adds a nullable, client-writable +<field>_time_zone+ column reader/validation,
    # and exposes +<field>_server_tz+/+<field>_record_tz+ computed JSON attributes.
    # The +<field>_time_zone+ column itself must already exist (added via migration).
    def time_zone_aware(*fields)
      fields.each do |field|
        time_zone_attr = :"#{field}_time_zone"

        validate do
          TimeZoneAware.validate_zone(self, time_zone_attr)
        end

        define_method(:"#{field}_server_tz") do
          TimeZoneAware.localize(read_attribute(field), TimeZoneAware.server_time_zone)
        end

        define_method(:"#{field}_record_tz") do
          zone = read_attribute(time_zone_attr).presence || TimeZoneAware.server_time_zone
          TimeZoneAware.localize(read_attribute(field), zone)
        end

        cattr_accessor :json_attrs unless respond_to?(:json_attrs)
        self.json_attrs = ::ThecoreBackendCommons.smart_merge(json_attrs || {}, {
          methods: [:"#{field}_server_tz", :"#{field}_record_tz"],
        })
      end
    end
  end

  # main.time_zone is read at most once per this many seconds per process; the process that saves a
  # main setting forgets it at once (SettingHook), the others see a change within this delay (BC-058).
  CACHE_SECONDS = 60

  # Included into ThecoreSettings::Setting (config/initializers/activity_log.rb).
  module SettingHook
    extend ActiveSupport::Concern

    included do
      after_commit :forget_server_time_zone, if: -> { ns.to_s == 'main' }
    end

    private

    def forget_server_time_zone
      TimeZoneAware.reset!
    end
  end

  # The deployment-wide IANA time zone identifier (ThecoreSettings ns: :main, key: :time_zone),
  # or nil when unset — callers treat a nil zone as "leave the UTC value unshifted". Read directly,
  # not through thecore_settings' per-process namespace cache, which never saw a later change.
  def self.server_time_zone
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    cached = @server_time_zone
    return cached[:value] if cached && now < cached[:expires_at]

    value = ThecoreSettings::Setting.where(ns: 'main', key: 'time_zone').pick(:raw).presence
    @server_time_zone = { value: value, expires_at: now + CACHE_SECONDS }
    value
  end

  # Forgets the cached server zone: the next server_time_zone reads it again.
  def self.reset!
    @server_time_zone = nil
  end

  # NULL-safe: localizes +value+ (a UTC datetime) to +zone_name+, or returns it
  # unshifted when there is no zone to localize to (nil value, blank/invalid zone name).
  def self.localize(value, zone_name)
    return nil if value.nil?

    zone = zone_name.present? ? ActiveSupport::TimeZone[zone_name] : nil
    zone ? value.in_time_zone(zone) : value
  end

  # Blank, or an IANA identifier (TZInfo::Timezone, e.g. "Europe/Rome", "UTC"): Rails' friendly
  # names ("Rome") are refused, so a stored zone means the same to every client (BC-056, #31).
  def self.valid_zone?(value)
    value.blank? || iana_identifiers.include?(value)
  end

  def self.iana_identifiers
    @iana_identifiers ||= TZInfo::Timezone.all_identifiers.to_set.freeze
  end

  def self.validate_zone(record, attr)
    record.errors.add(attr, :invalid) unless valid_zone?(record.read_attribute(attr))
  end
end
