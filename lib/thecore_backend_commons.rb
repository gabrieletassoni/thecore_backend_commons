require "ostruct"
require "web-push" # gem for VAPID web push (pushpad/web-push, actively maintained)
require "thecore_auth_commons"
require "thecore_background_jobs"
require "solid_cable" # Action Cable production adapter (#11): loads its engine and SolidCable::Message
require "rails-i18n"
require "devise-i18n"
require "http_accept_language"
require "roo" # .xlsx and .csv only (thecore_backend_commons#9: no roo-xls, spreadsheet is GPL-3.0)
require "active_storage_validations"
require "ulid"
require "csv"
require "seed_dump"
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

  # Origins Action Cable accepts besides the app's own (allow_same_origin_as_host): the exact
  # origins listed, comma-separated, in +list+ (ACTION_CABLE_ALLOWED_ORIGINS, e.g.
  # "https://app.example.com,http://localhost:5173"; a trailing slash is dropped), plus "file://"
  # (mobile app shells) and nil (no Origin header: native clients). BC-074, #21.
  def self.action_cable_allowed_origins(list)
    list.to_s.split(",").map { |origin| origin.strip.chomp("/") }.compact_blank + ["file://", nil]
  end
end
