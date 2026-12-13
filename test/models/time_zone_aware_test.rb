# frozen_string_literal: true

require 'test_helper'

# TimeZoneAware (BC-055..BC-059), declared on PushMessage's sent_at, received_at, read_at.
class TimeZoneAwareTest < ActiveSupport::TestCase
  TEN_UTC = Time.utc(2026, 7, 1, 10, 0, 0)

  setup do
    @subscriber = PushSubscriber.subscribe_for(create_user, endpoint: 'https://example.com/push/tz')
    server_time_zone(nil)
  end

  teardown { server_time_zone(nil) }

  def server_time_zone(value)
    ThecoreSettings::Setting.where(ns: 'main', key: 'time_zone').delete_all
    ThecoreSettings::Setting.create!(ns: 'main', key: 'time_zone', raw: value) if value
    Settings.unload!
    TimeZoneAware.reset! if TimeZoneAware.respond_to?(:reset!)
  end

  def new_message(**attributes)
    PushMessage.new(push_subscriber: @subscriber, title: 'Hi', body: 'Hello', **attributes)
  end

  test 'BC-055 a declared field gets _server_tz and _record_tz, a zone validation and its json_attrs methods' do
    msg = new_message(sent_at: TEN_UTC)
    assert_respond_to msg, :sent_at_server_tz
    assert_respond_to msg, :sent_at_record_tz

    msg.sent_at_time_zone = 'bogus'
    assert_not msg.valid?
    assert_includes msg.errors.details[:sent_at_time_zone], { error: :invalid }

    assert_equal %i[sent_at_server_tz sent_at_record_tz received_at_server_tz received_at_record_tz
                    read_at_server_tz read_at_record_tz],
                 PushMessage.json_attrs[:methods].last(6)
  end

  test 'BC-056 only blank and IANA identifiers are valid zones' do
    [nil, '', 'Europe/Rome', 'UTC', 'America/Argentina/Buenos_Aires'].each do |zone|
      assert new_message(sent_at_time_zone: zone).valid?, zone.inspect
    end

    ['Rome', 'Eastern Time (US & Canada)', '+02:00', '2', 'Mars/Base', 'bogus'].each do |zone|
      msg = new_message(sent_at_time_zone: zone)
      assert_not msg.valid?, zone.inspect
      assert_includes msg.errors.details[:sent_at_time_zone], { error: :invalid }, zone.inspect
    end
  end

  test "BC-057 the record's zone localizes _record_tz, rendered with its offset in JSON" do
    msg = new_message(sent_at: TEN_UTC, sent_at_time_zone: 'America/New_York')

    assert_equal Time.find_zone('America/New_York').local(2026, 7, 1, 6), msg.sent_at_record_tz
    assert_equal '2026-07-01T06:00:00.000-04:00', msg.sent_at_record_tz.as_json
  end

  test 'BC-057 a blank record zone uses the server zone; _server_tz uses only the server zone' do
    server_time_zone('Europe/Rome')
    msg = new_message(sent_at: TEN_UTC, sent_at_time_zone: 'America/New_York', read_at: TEN_UTC)

    assert_equal '2026-07-01T12:00:00.000+02:00', msg.read_at_record_tz.as_json
    assert_equal '2026-07-01T12:00:00.000+02:00', msg.sent_at_server_tz.as_json
  end

  test 'BC-057 with no zone at all the UTC value is unchanged, and a nil field gives nil' do
    msg = new_message(sent_at: TEN_UTC)

    assert_equal TEN_UTC, msg.sent_at_record_tz
    assert_equal 'UTC', msg.sent_at_record_tz.zone
    assert_nil msg.received_at_record_tz
    assert_nil msg.received_at_server_tz
  end

  test 'BC-059 localize: nil stays nil, a zone shifts, blank or unknown leaves the value unchanged' do
    assert_nil TimeZoneAware.localize(nil, 'Europe/Rome')
    assert_equal '2026-07-01 12:00:00 +0200', TimeZoneAware.localize(TEN_UTC, 'Europe/Rome').to_s
    ['', nil, '+02:00', '2', 'Mars/Base'].each do |zone|
      assert_equal TEN_UTC, TimeZoneAware.localize(TEN_UTC, zone), zone.inspect
    end
  end

  test 'BC-059 valid_zone?: blank is valid, a known zone is valid, anything else is not' do
    assert TimeZoneAware.valid_zone?(nil)
    assert TimeZoneAware.valid_zone?('')
    assert TimeZoneAware.valid_zone?('Europe/Rome')
    assert_not TimeZoneAware.valid_zone?('Mars/Base')
  end

  test 'BC-059 a model declaring a field without its _time_zone column is valid and uses the server zone' do
    server_time_zone('Europe/Rome')
    model = Class.new(ApplicationRecord) do
      self.table_name = 'push_subscribers'
      include TimeZoneAware

      time_zone_aware :expired_at
    end

    record = model.new(user_id: 1, endpoint: 'https://example.com/push/anon', expired_at: TEN_UTC)
    assert record.valid?
    assert_equal '2026-07-01T12:00:00.000+02:00', record.expired_at_record_tz.as_json
  end
end
