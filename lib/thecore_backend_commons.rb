require "web-push" # gem for VAPID web push (pushpad/web-push, actively maintained)
require "thecore_auth_commons"
require "thecore_background_jobs"
require "solid_cable" # Action Cable production adapter (#11): loads its engine and SolidCable::Message
require "rails-i18n"
require "devise-i18n"
require "deep_merge/rails_compat"

require "thecore_backend_commons/version"
require "thecore_backend_commons/engine"
require "thecore_backend_commons/smtp_config"
require "thecore_backend_commons/smtp_tester"
require "thecore_backend_commons/push_notification_service"
require "thecore_backend_commons/default_module_registry"
require "thecore_backend_commons/activity_log"
require "thecore_backend_commons/jwt_decoder"

module ThecoreBackendCommons
  # Deep-merges +dest+ into +src+ (mutating and returning +src+), extending existing arrays
  # instead of replacing them — the way json_attrs are composed across concerns.
  # Lives here, not in model_driven_api: model_driven_api depends on this gem, so this gem's own
  # TimeZoneAware / BaseApplicationRecordConcern (and gems built on it) calling
  # ::ModelDrivenApi.smart_merge crashed with NameError in any app without model_driven_api.
  # ModelDrivenApi.smart_merge now delegates here.
  def self.smart_merge(src, dest)
    src.deeper_merge!(dest, extend_existing_arrays: true, merge_hash_arrays: true)
    src
  end

  # Local frontend dev servers (Vite, CRA/Next, Vue CLI) a frontend developer runs against any
  # backend: accepted by default (BC-086).
  LOCAL_FRONTEND_DEV_ORIGINS = %w[
    http://localhost:5173 http://localhost:3000 http://localhost:8080
    http://127.0.0.1:5173 http://127.0.0.1:3000 http://127.0.0.1:8080
  ].freeze

  # Origins Action Cable accepts besides the app's own (allow_same_origin_as_host, and the origin of
  # Rails' request.base_url behind a proxy: CableConnectionConcern, BC-087), convention over
  # configuration (#44):
  # - the origin of +frontend_url+ (FRONTEND_URL, scheme://host[:port]; blank or invalid: ignored
  #   with a warning on +logger+) (BC-085);
  # - the local frontend dev servers (LOCAL_FRONTEND_DEV_ORIGINS) (BC-086);
  # - the exact origins listed, comma-separated, in +extra+ (ACTION_CABLE_ALLOWED_ORIGINS, only
  #   additional frontends, e.g. "https://second.example.com"; a trailing slash is dropped) (BC-074);
  # - "file://" (mobile app shells) and nil (no Origin header: native clients).
  def self.action_cable_allowed_origins(extra = ENV.fetch("ACTION_CABLE_ALLOWED_ORIGINS", nil),
                                        frontend_url: ENV.fetch("FRONTEND_URL", nil), logger: Rails.logger)
    listed = extra.to_s.split(",").map { |origin| origin.strip.chomp("/") }.compact_blank
    ([origin_of_frontend_url(frontend_url, logger)] + listed + LOCAL_FRONTEND_DEV_ORIGINS).compact.uniq +
      ["file://", nil]
  end

  # "scheme://host[:port]" of an http(s) URL (lowercase, default port dropped, as browsers send the
  # Origin header), or nil with a warning when the URL is blank or not an absolute http(s) URL.
  def self.origin_of_frontend_url(url, logger)
    uri = URI.parse(url.to_s.strip)
    raise URI::InvalidURIError unless uri.is_a?(URI::HTTP) && uri.host.present?

    origin_of(uri)
  rescue URI::InvalidURIError
    logger&.warn("[thecore_backend_commons] FRONTEND_URL #{url.to_s.strip.inspect} is not an http(s) URL: " \
                 "its origin is not added to the WebSocket allowed origins (set FRONTEND_URL, or list the " \
                 "frontend in ACTION_CABLE_ALLOWED_ORIGINS)")
    nil
  end
  private_class_method :origin_of_frontend_url

  def self.origin_of(uri)
    port = uri.port == uri.default_port ? "" : ":#{uri.port}"
    "#{uri.scheme.downcase}://#{uri.host.downcase}#{port}"
  end
  private_class_method :origin_of
end
