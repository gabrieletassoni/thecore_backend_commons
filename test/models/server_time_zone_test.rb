# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# BC-058: the server zone is main.time_zone, read directly with a 60 s per-process cache (#32).
class ServerTimeZoneTest < ActiveSupport::TestCase
  setup do
    ThecoreSettings::Setting.where(ns: 'main', key: 'time_zone').delete_all
    TimeZoneAware.reset!
  end

  teardown { TimeZoneAware.reset! }

  def insert_without_callbacks(raw)
    ThecoreSettings::Setting.insert_all([{ ns: 'main', key: 'time_zone', raw: raw, kind: 'string' }]) # rubocop:disable Rails/SkipsModelValidations -- another process's write
  end

  test 'BC-058 the stored value, nil when blank, an unknown name as is' do
    assert_nil TimeZoneAware.server_time_zone

    { 'Europe/Rome' => 'Europe/Rome', '' => nil, 'Mars/Base' => 'Mars/Base' }.each do |raw, expected|
      ThecoreSettings::Setting.where(ns: 'main', key: 'time_zone').delete_all
      ThecoreSettings::Setting.create!(ns: 'main', key: 'time_zone', raw: raw)
      assert_equal expected, TimeZoneAware.server_time_zone, raw.inspect
    end
  end

  test 'BC-058 a value written by another process is seen within 60 seconds, without a restart' do
    assert_nil TimeZoneAware.server_time_zone
    insert_without_callbacks('Europe/Rome')

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Process.stub(:clock_gettime, now + 30) { assert_nil TimeZoneAware.server_time_zone }
    Process.stub(:clock_gettime, now + 61) { assert_equal 'Europe/Rome', TimeZoneAware.server_time_zone }
  end

  test 'BC-058 saving a main setting forgets the cached zone at once in that process' do
    assert_nil TimeZoneAware.server_time_zone

    ThecoreSettings::Setting.create!(ns: 'main', key: 'time_zone', raw: 'Asia/Tokyo')

    assert_equal 'Asia/Tokyo', TimeZoneAware.server_time_zone
  end

  test 'BC-058 within the cache no query runs' do
    TimeZoneAware.server_time_zone
    queries = []
    counter = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('thecore_settings') }

    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { 3.times { TimeZoneAware.server_time_zone } }

    assert_empty queries
  end
end
