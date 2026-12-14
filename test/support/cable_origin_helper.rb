# frozen_string_literal: true

# Action Cable's own handshake origin check (ActionCable::Connection::Base#allow_request_origin?),
# through the host's ApplicationCable::Connection with CableConnectionConcern, as in production, on a
# backend served at https://backend.example unless +url+ and +headers+ say otherwise.
module CableOriginHelper
  BACKEND_HOST = 'backend.example'
  LOCAL_DEV = %w[http://localhost:5173 http://localhost:3000 http://localhost:8080
                 http://127.0.0.1:5173 http://127.0.0.1:3000 http://127.0.0.1:8080].freeze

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
