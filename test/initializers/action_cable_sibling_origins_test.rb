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
    https = { url: 'https://myapp3dev-acme-admin.labs.example.com/cable',
              headers: { 'HTTP_HOST' => 'myapp3dev-acme-admin.labs.example.com' } }

    assert origin_allowed?('https://myapp3dev-acme-default.labs.example.com', allowed, **https)
    assert origin_allowed?('https://myapp3dev-acme-user.labs.example.com', allowed, **https)
    assert origin_allowed?('https://myapp3dev-acme-user.labs.example.com:8443', allowed, **https)
    assert_not origin_allowed?('http://myapp3dev-acme-user.labs.example.com', allowed, **https)
    assert_not origin_allowed?('https://evil.example', allowed, **https)
    assert_not origin_allowed?('https://labs.example.com', allowed, **https)
    assert_not origin_allowed?('https://xlabs.example.com', allowed, **https)
    assert_not origin_allowed?('https://evil-labs.example.com.attacker.io', allowed, **https)
    assert_not origin_allowed?('https://user.labs.example.com.attacker.io', allowed, **https)
    assert_not origin_allowed?('null', allowed, **https)
    assert_not origin_allowed?('https://a b.labs.example.com', allowed, **https)

    http = { url: 'http://myapp.acme.lan/cable', headers: { 'HTTP_HOST' => 'myapp.acme.lan' } }
    assert origin_allowed?('http://planner.acme.lan', allowed, **http)
    assert_not origin_allowed?('https://planner.acme.lan', allowed, **http)
  end

  test 'BC-088 behind a proxy the sibling rule uses the host Rails sees' do
    allowed = origins_for(nil, frontend_url: nil)
    proxied = { url: 'http://backend:3000/cable',
                headers: { 'HTTP_HOST' => 'backend:3000', 'HTTP_X_FORWARDED_HOST' => 'api.acme.it',
                           'HTTP_X_FORWARDED_PROTO' => 'https' } }

    assert origin_allowed?('https://planner.acme.it', allowed, **proxied)
    assert_not origin_allowed?('https://planner.evil.it', allowed, **proxied)
  end

  test 'BC-088 no sibling rule for an IP address, a single-label host or a parent that is a TLD' do
    allowed = origins_for(nil, frontend_url: nil)

    { 'https://10.0.0.5/cable' => ['10.0.0.5', 'https://10.0.0.6'],
      'https://[fd00::5]/cable' => ['[fd00::5]', 'https://[fd00::6]'],
      'https://backend/cable' => %w[backend https://frontend],
      'https://acme.it/cable' => ['acme.it', 'https://evil.it'] }.each do |url, (host, origin)|
      assert_not origin_allowed?(origin, allowed, url:, headers: { 'HTTP_HOST' => host }), url
    end
  end
end
