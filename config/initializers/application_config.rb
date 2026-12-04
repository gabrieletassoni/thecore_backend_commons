Rails.application.config.relative_url_root = ENV.fetch("RAILS_RELATIVE_URL_ROOT", "/")
Rails.application.config.assets.prefix = "#{ENV.fetch("RAILS_RELATIVE_URL_ROOT", "")}/assets".gsub('//', '/')

Rails.application.config.active_storage.configure :Disk, root: Rails.root.join("storage")
Rails.application.config.active_storage.routes_prefix = ENV.fetch("RAILS_RELATIVE_URL_ROOT", "")

Rails.application.config.action_mailer.delivery_method = :smtp

Rails.application.config.action_cable.allowed_request_origins = [/http:\/\/*/, /https:\/\/*/, /file:\/\/*/, 'file://', nil]

# The production queue adapter (Solid Queue), the job failure policy and the failure logger are
# imposed by thecore_background_jobs since 3.1, not here (thecore ADR 0017, docs/adr/0001 and 0002).
