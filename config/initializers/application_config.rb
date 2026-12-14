Rails.application.config.relative_url_root = ENV.fetch("RAILS_RELATIVE_URL_ROOT", "/")
# The asset pipeline is the host's choice (Sprockets for RailsAdmin, or none in an API-only app): this
# gem declares none, and sets the prefix only where one defines config.assets (host contract, thecore
# ADR 0014 kind C; thecore_generators#30).
if Rails.application.config.respond_to?(:assets)
  Rails.application.config.assets.prefix = "#{ENV.fetch("RAILS_RELATIVE_URL_ROOT", "")}/assets".gsub('//', '/')
end

Rails.application.config.active_storage.routes_prefix = ENV.fetch("RAILS_RELATIVE_URL_ROOT", "")

# Production mail goes through SMTP (SmtpDeliverable / SmtpConfig read the settings at send time);
# development and test keep the host's own delivery method (:test in test): BC-073, #17.
Rails.application.config.action_mailer.delivery_method = :smtp if Rails.env.production?

# WebSocket handshakes: the app's own origin (also as Rails' request.base_url behind a proxy:
# CableConnectionConcern), FRONTEND_URL's origin, the local frontend dev servers, the extra origins
# listed in ACTION_CABLE_ALLOWED_ORIGINS, no Origin and file:// (BC-074, BC-085..BC-087; #21, #44).
Rails.application.config.action_cable.allow_same_origin_as_host = true
Rails.application.config.action_cable.allowed_request_origins =
  ThecoreBackendCommons.action_cable_allowed_origins(ENV.fetch("ACTION_CABLE_ALLOWED_ORIGINS", nil),
                                                     frontend_url: ENV.fetch("FRONTEND_URL", nil),
                                                     logger: Rails.logger)

# The production queue adapter (Solid Queue), the job failure policy and the failure logger are
# imposed by thecore_background_jobs since 3.1, not here (thecore ADR 0017, docs/adr/0001 and 0002).
