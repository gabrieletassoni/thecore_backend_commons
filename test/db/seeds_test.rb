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

  test 'BC-041 a new installation gets a VAPID pair and the defaults, and a reseed changes nothing' do
    ThecoreSettings::Setting.where(ns: 'vapid').delete_all
    output = run_seeds

    assert_equal [88, 44], [raw('vapid', 'public_key').length, raw('vapid', 'private_key').length]
    assert_equal ['', '500'], [raw('vapid', 'contact_email'), raw('vapid', 'max_messages_per_subscriber')]
    assert_includes output, 'Generated new VAPID key pair'

    before = ThecoreSettings::Setting.where(ns: 'vapid').order(:key).pluck(:key, :raw)
    run_seeds
    assert_equal before, ThecoreSettings::Setting.where(ns: 'vapid').order(:key).pluck(:key, :raw)
  end

  test 'BC-041 a blank public key with a private key left writes both keys of a new pair and asks to re-subscribe' do
    ThecoreSettings::Setting.where(ns: 'vapid').delete_all
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'public_key', raw: '')
    ThecoreSettings::Setting.create!(ns: 'vapid', key: 'private_key', raw: 'old-private')

    output = run_seeds

    public_key = raw('vapid', 'public_key')
    private_key = raw('vapid', 'private_key')
    assert_not_equal 'old-private', private_key
    assert_equal public_key, vapid_public_key_of(private_key), 'the two keys are one pair'
    assert_match(/every browser must subscribe again/i, output)
  end

  test 'BC-054 the smtp rows are seeded blank, without delivery_method, and kept when set' do
    ThecoreSettings::Setting.where(ns: 'smtp').delete_all
    ThecoreSettings::Setting.create!(ns: 'smtp', key: 'address', raw: 'smtp.example.com')
    run_seeds

    keys = %w[from address port domain user_name password authentication enable_starttls_auto]
    assert_equal keys.sort, ThecoreSettings::Setting.where(ns: 'smtp').pluck(:key).sort
    assert_equal 'smtp.example.com', raw('smtp', 'address')
    assert_equal [''], ThecoreSettings::Setting.where(ns: 'smtp').where.not(key: 'address').distinct.pluck(:raw)

    ThecoreSettings::Setting.where(ns: 'smtp', key: 'address').delete_all
    assert_equal({ port: 587, tls: false, enable_starttls_auto: true }, ThecoreBackendCommons::SmtpConfig.delivery_options)
  end

  test 'BC-054 an existing smtp.delivery_method row is left untouched' do
    ThecoreSettings::Setting.where(ns: 'smtp', key: 'delivery_method').delete_all
    ThecoreSettings::Setting.create!(ns: 'smtp', key: 'delivery_method', raw: 'smtp')
    run_seeds

    assert_equal 'smtp', raw('smtp', 'delivery_method')
  end

  test 'BC-080 main.app_name is seeded, and an existing value is kept' do
    ThecoreSettings::Setting.where(ns: 'main', key: 'app_name').delete_all
    run_seeds
    assert_equal 'The Core by Gabriele Tassoni', raw('main', 'app_name')

    ThecoreSettings::Setting.find_by(ns: 'main', key: 'app_name').update!(raw: 'Acme')
    run_seeds
    assert_equal 'Acme', raw('main', 'app_name')
  end

  private

  # The uncompressed public point (base64url, as WebPush stores it) of a VAPID private key.
  def vapid_public_key_of(private_key)
    group = OpenSSL::PKey::EC::Group.new('prime256v1')
    scalar = OpenSSL::BN.new(Base64.urlsafe_decode64(private_key), 2)
    Base64.urlsafe_encode64(group.generator.mul(scalar).to_octet_string(:uncompressed))
  end
end
