# frozen_string_literal: true

require 'test_helper'

# BC-088, BC-089: the other frontends of an installation, with no configuration: sibling subdomains
# of the backend's host (CableConnectionConcern + ThecoreBackendCommons.sibling_origin?) and a
# FRONTEND_URL list. Checked by Action Cable's own handshake test, as in action_cable_origins_test.rb.
class ActionCableSiblingOriginsTest < ActiveSupport::TestCase
  include CableOriginHelper

  test 'BC-089 FRONTEND_URL may list several frontends, comma-separated' do
    log = StringIO.new
    allowed = origins_for(nil, frontend_url: 'https://one.example/app, https://two.example:8443 ,nope',
                               logger: Logger.new(log))

    assert_equal %w[https://one.example https://two.example:8443], allowed.first(2)
    assert origin_allowed?('https://one.example', allowed)
    assert origin_allowed?('https://two.example:8443', allowed)
    assert_match(/FRONTEND_URL "nope"/, log.string)
  end

  test "BC-088 sibling subdomains of the backend's host are accepted on its scheme" do
    allowed = origins_for(nil, frontend_url: nil)
    https = { url: 'https://mytask3dev-imas-admin.labs.bancolini.com/cable',
              headers: { 'HTTP_HOST' => 'mytask3dev-imas-admin.labs.bancolini.com' } }

    assert origin_allowed?('https://mytask3dev-imas-default.labs.bancolini.com', allowed, **https)
    assert origin_allowed?('https://mytask3dev-imas-user.labs.bancolini.com', allowed, **https)
    assert origin_allowed?('https://mytask3dev-imas-user.labs.bancolini.com:8443', allowed, **https)
    assert_not origin_allowed?('http://mytask3dev-imas-user.labs.bancolini.com', allowed, **https)
    assert_not origin_allowed?('https://evil.example', allowed, **https)
    assert_not origin_allowed?('https://labs.bancolini.com', allowed, **https)
    assert_not origin_allowed?('https://xlabs.bancolini.com', allowed, **https)
    assert_not origin_allowed?('https://evil-labs.bancolini.com.attacker.io', allowed, **https)
    assert_not origin_allowed?('https://user.labs.bancolini.com.attacker.io', allowed, **https)
    assert_not origin_allowed?('null', allowed, **https)
    assert_not origin_allowed?('https://a b.labs.bancolini.com', allowed, **https)

    http = { url: 'http://mytask.imas.lan/cable', headers: { 'HTTP_HOST' => 'mytask.imas.lan' } }
    assert origin_allowed?('http://planner.imas.lan', allowed, **http)
    assert_not origin_allowed?('https://planner.imas.lan', allowed, **http)
  end

  test 'BC-088 behind a proxy the sibling rule uses the host Rails sees' do
    allowed = origins_for(nil, frontend_url: nil)
    proxied = { url: 'http://backend:3000/cable',
                headers: { 'HTTP_HOST' => 'backend:3000', 'HTTP_X_FORWARDED_HOST' => 'api.imas.it',
                           'HTTP_X_FORWARDED_PROTO' => 'https' } }

    assert origin_allowed?('https://planner.imas.it', allowed, **proxied)
    assert_not origin_allowed?('https://planner.evil.it', allowed, **proxied)
  end

  test 'BC-088 no sibling rule for an IP address, a single-label host or a parent that is a TLD' do
    allowed = origins_for(nil, frontend_url: nil)

    { 'https://10.0.0.5/cable' => ['10.0.0.5', 'https://10.0.0.6'],
      'https://[fd00::5]/cable' => ['[fd00::5]', 'https://[fd00::6]'],
      'https://backend/cable' => %w[backend https://frontend],
      'https://imas.it/cable' => ['imas.it', 'https://evil.it'] }.each do |url, (host, origin)|
      assert_not origin_allowed?(origin, allowed, url:, headers: { 'HTTP_HOST' => host }), url
    end
  end
end
