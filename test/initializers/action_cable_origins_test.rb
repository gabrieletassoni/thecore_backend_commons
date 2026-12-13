# frozen_string_literal: true

require 'test_helper'

# BC-074: which Origins may open the WebSocket. Checked by Action Cable's own handshake test
# (ActionCable::Connection::Base#allow_request_origin?) on a backend served at
# https://backend.example.
class ActionCableOriginsTest < ActiveSupport::TestCase
  BACKEND_HOST = 'backend.example'

  test "BC-074 by default only the app's own origin, no Origin and file:// are accepted" do
    allowed = ThecoreBackendCommons.action_cable_allowed_origins(nil)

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
    allowed = ThecoreBackendCommons.action_cable_allowed_origins(' https://frontend.example, http://localhost:5173/ ,,')

    assert_equal ['https://frontend.example', 'http://localhost:5173', 'file://', nil], allowed
    assert origin_allowed?('https://frontend.example', allowed)
    assert origin_allowed?('http://localhost:5173', allowed)
    assert origin_allowed?('https://backend.example', allowed)
    assert origin_allowed?(nil, allowed)
    assert origin_allowed?('file://', allowed)
    assert_not origin_allowed?('https://evil.example', allowed)
    assert_not origin_allowed?('https://frontend.example.evil.example', allowed)
  end

  test "BC-074 the app boots with the variable's origins and the same-origin check on" do
    config = Rails.application.config.action_cable
    assert_equal ThecoreBackendCommons.action_cable_allowed_origins(ENV.fetch('ACTION_CABLE_ALLOWED_ORIGINS', nil)),
                 config.allowed_request_origins
    assert config.allow_same_origin_as_host
  end

  private

  def origin_allowed?(origin, allowed)
    server_config = ActionCable::Server::Configuration.new
    server_config.allowed_request_origins = allowed
    server_config.allow_same_origin_as_host = Rails.application.config.action_cable.allow_same_origin_as_host
    server_config.logger = Logger.new(nil)
    server = ActionCable::Server::Base.new(config: server_config)
    env = Rack::MockRequest.env_for("https://#{BACKEND_HOST}/cable", 'HTTP_HOST' => BACKEND_HOST)
    env['HTTP_ORIGIN'] = origin if origin
    ActionCable::Connection::Base.new(server, env).send(:allow_request_origin?)
  end
end
