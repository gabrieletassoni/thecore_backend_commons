# frozen_string_literal: true

require 'test_helper'

# BC-074, BC-085..BC-087: which Origins may open the WebSocket. Checked by Action Cable's own
# handshake test (ActionCable::Connection::Base#allow_request_origin?, through the host's
# ApplicationCable::Connection with CableConnectionConcern, as in production) on a backend served
# at https://backend.example.
class ActionCableOriginsTest < ActiveSupport::TestCase
  BACKEND_HOST = 'backend.example'
  LOCAL_DEV = %w[http://localhost:5173 http://localhost:3000 http://localhost:8080
                 http://127.0.0.1:5173 http://127.0.0.1:3000 http://127.0.0.1:8080].freeze

  test "BC-074 with nothing set only the app's own origin, the local dev servers, no Origin and file:// are accepted" do
    allowed = origins_for(nil, frontend_url: nil)

    assert_equal LOCAL_DEV + ['file://', nil], allowed
    assert origin_allowed?('https://backend.example', allowed)
    assert origin_allowed?(nil, allowed)
    assert origin_allowed?('file://', allowed)
    assert_not origin_allowed?('https://evil.example', allowed)
    assert_not origin_allowed?('http://evil.example', allowed)
    assert_not origin_allowed?('https://frontend.example', allowed)
    assert_not origin_allowed?('null', allowed)
    assert_not origin_allowed?('chrome-extension://abc', allowed)
  end

  test 'BC-074 ACTION_CABLE_ALLOWED_ORIGINS adds a comma-separated list of exact origins' do
    allowed = origins_for(' https://frontend.example, http://localhost:5173/ ,,', frontend_url: nil)

    assert_equal ['https://frontend.example'] + LOCAL_DEV + ['file://', nil], allowed
    assert origin_allowed?('https://frontend.example', allowed)
    assert origin_allowed?('http://localhost:5173', allowed)
    assert origin_allowed?('https://backend.example', allowed)
    assert origin_allowed?(nil, allowed)
    assert origin_allowed?('file://', allowed)
    assert_not origin_allowed?('https://evil.example', allowed)
    assert_not origin_allowed?('https://frontend.example.evil.example', allowed)
  end

  test 'BC-074 ACTION_CABLE_ALLOWED_ORIGINS is additive to FRONTEND_URL' do
    allowed = origins_for('https://second.example', frontend_url: 'https://frontend.example')

    assert origin_allowed?('https://frontend.example', allowed)
    assert origin_allowed?('https://second.example', allowed)
    assert_not origin_allowed?('https://evil.example', allowed)
  end

  test "BC-074 the app boots with FRONTEND_URL's and the variable's origins and the same-origin check on" do
    config = Rails.application.config.action_cable
    assert_equal ThecoreBackendCommons.action_cable_allowed_origins(ENV.fetch('ACTION_CABLE_ALLOWED_ORIGINS', nil),
                                                                    frontend_url: ENV.fetch('FRONTEND_URL', nil),
                                                                    logger: Logger.new(nil)),
                 config.allowed_request_origins
    assert config.allow_same_origin_as_host
  end

  test "BC-085 FRONTEND_URL's origin is accepted: scheme, host and a non-default port, no path" do
    {
      'https://frontend.example/app/login?x=1' => 'https://frontend.example',
      ' HTTPS://Frontend.Example:443/ ' => 'https://frontend.example',
      'http://frontend.example:8081' => 'http://frontend.example:8081',
      'http://frontend.example:80' => 'http://frontend.example'
    }.each do |frontend_url, origin|
      allowed = origins_for(nil, frontend_url:)

      assert_equal origin, allowed.first, frontend_url
      assert origin_allowed?(origin, allowed), frontend_url
    end
    allowed = origins_for(nil, frontend_url: 'https://frontend.example')
    assert_not origin_allowed?('http://frontend.example', allowed)
    assert_not origin_allowed?('https://frontend.example:8443', allowed)
    assert_not origin_allowed?('https://frontend.example.evil.example', allowed)
  end

  test 'BC-085 a blank or invalid FRONTEND_URL is ignored with a warning' do
    invalid = ['', '   ', 'frontend.example', 'ftp://frontend.example', 'https://', 'http://exa mple.com', 'not a url']
    invalid.each do |url|
      log = StringIO.new
      allowed = origins_for(nil, frontend_url: url, logger: Logger.new(log))

      assert_equal LOCAL_DEV + ['file://', nil], allowed, url.inspect
      assert_match(/FRONTEND_URL/, log.string, url.inspect)
    end
    log = StringIO.new
    origins_for(nil, frontend_url: nil, logger: Logger.new(log))
    assert_match(/FRONTEND_URL/, log.string)
  end

  test 'BC-086 the local frontend dev servers are accepted on localhost and 127.0.0.1' do
    allowed = origins_for(nil, frontend_url: 'https://frontend.example')

    LOCAL_DEV.each { |origin| assert origin_allowed?(origin, allowed), origin }
    assert_not origin_allowed?('http://localhost:4000', allowed)
    assert_not origin_allowed?('https://localhost:5173', allowed)
    assert_not origin_allowed?('http://localhost', allowed)
  end

  test "BC-087 behind a proxy the origin Rails' request.base_url gives is accepted" do
    allowed = origins_for(nil, frontend_url: nil)
    forwarded = { 'HTTP_HOST' => 'backend:3000', 'HTTP_X_FORWARDED_HOST' => BACKEND_HOST,
                  'HTTP_X_FORWARDED_PROTO' => 'https' }

    assert origin_allowed?('https://backend.example', allowed, url: 'http://backend:3000/cable', headers: forwarded)
    assert_not origin_allowed?('http://backend.example', allowed, url: 'http://backend:3000/cable', headers: forwarded)
    assert_not origin_allowed?('https://evil.example', allowed, url: 'http://backend:3000/cable', headers: forwarded)
    # Without the forwarded headers the internal address is the app's own origin, the public one is not.
    internal = { 'HTTP_HOST' => 'backend:3000' }
    assert_not origin_allowed?('https://backend.example', allowed, url: 'http://backend:3000/cable', headers: internal)
    assert origin_allowed?('http://backend:3000', allowed, url: 'http://backend:3000/cable', headers: internal)
  end

  private

  def origins_for(extra, frontend_url:, logger: Logger.new(nil))
    ThecoreBackendCommons.action_cable_allowed_origins(extra, frontend_url:, logger:)
  end

  def origin_allowed?(origin, allowed, url: "https://#{BACKEND_HOST}/cable", headers: { 'HTTP_HOST' => BACKEND_HOST })
    server_config = ActionCable::Server::Configuration.new
    server_config.allowed_request_origins = allowed
    server_config.allow_same_origin_as_host = Rails.application.config.action_cable.allow_same_origin_as_host
    server_config.logger = Logger.new(nil)
    server = ActionCable::Server::Base.new(config: server_config)
    env = Rack::MockRequest.env_for(url, headers)
    env['HTTP_ORIGIN'] = origin if origin
    ApplicationCable::Connection.new(server, env).send(:allow_request_origin?)
  end
end
