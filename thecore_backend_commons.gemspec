$:.push File.expand_path("lib", __dir__)

require_relative "lib/thecore_backend_commons/version"

Gem::Specification.new do |spec|
  spec.name = "thecore_backend_commons"
  spec.version = ThecoreBackendCommons::VERSION
  spec.authors = ["Gabriele Tassoni"]
  spec.email = ["g.tassoni@bancolini.com"]
  spec.homepage = "https://github.com/gabrieletassoni/thecore_backend_commons"
  spec.summary = "Thecore 3 foundations for the Web UI Backend."
  spec.description = "Wrapper to keep all the common libraries and setups needed by Thecore UI Backend(s)."
  spec.license = "MIT"

  # Prevent pushing this gem to RubyGems.org. To allow pushes either set the "allowed_push_host"
  # to allow pushing to a single host or delete this section to allow pushing to any host.
  spec.metadata["allowed_push_host"] = "https://rubygems.org"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/gabrieletassoni/thecore_backend_commons"
  spec.metadata["changelog_uri"] = "https://github.com/gabrieletassoni/thecore_backend_commons/blob/master/CHANGELOG.md"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db,lib}/**/*", "LICENSE", "Rakefile", "README.md"]
  end

  # The Rails line of the ATOM CI line atom-ci/v3 (thecore ADR 0012): the only line this gem is
  # tested on. The upper bound stays because ATOMs commit no Gemfile.lock.
  spec.add_dependency "rails", ">= 8.1", "< 8.2"
  # 3.7: User#active_for_authentication? refuses a locked user; the ActionCable connection asks it
  # (private ticket 6051). 3.14: blank settings rows are seeded (AUTH-014), which the smtp seeds rely on (#13).
  spec.add_dependency "thecore_auth_commons", "~> 3.14"
  # 3.1: Solid Queue runtime; the production queue adapter, the job failure policy and
  # DiscardedJobLogger moved there from this gem (thecore ADR 0017, #10).
  spec.add_dependency "thecore_background_jobs", "~> 3.1"
  # Action Cable's production adapter: Solid Cable, its table in the app's own database (thecore
  # ADR 0017 stage 2, #11). 4.1: broadcasts are written by a per-process writer thread.
  spec.add_dependency "solid_cable", "~> 4.1"
  spec.add_dependency "ostruct"
  # Settings read here directly (SMTP, VAPID, time zone, record-change messages); also reached through
  # thecore_auth_commons, declared because this gem names ThecoreSettings itself.
  # 3.7: secret settings (#13).
  spec.add_dependency "thecore_settings", "~> 3.7"
  # The WebSocket JWT's default decoder (ThecoreBackendCommons.jwt_decoder, HS256 verify).
  spec.add_dependency "jwt", ">= 2.5", "< 4"
  # ThecoreBackendCommons.smart_merge (json_attrs composition), moved here from model_driven_api
  spec.add_dependency "deep_merge", "~> 1.2"
  # https://github.com/svenfuchs/rails-i18n
  spec.add_dependency "rails-i18n", "~> 8.0"
  # https://github.com/tigrish/devise-i18n
  spec.add_dependency "devise-i18n", "~> 1.10"
  # Auto Locale
  # A gem which helps you detect the users preferred language, as sent by the "Accept-Language" HTTP header.
  # https://github.com/iain/http_accept_language
  spec.add_dependency "http_accept_language", "~> 2.1"
  # Spreadsheet import: .xlsx and .csv only. .xls was dropped with roo-xls, whose `spreadsheet` gem
  # is GPL-3.0 (thecore_backend_commons#9, 2026-12-07): never add roo-xls back.
  # https://github.com/roo-rb/roo
  spec.add_dependency "roo", "~> 3.0"
  # https://github.com/igorkasyanchuk/active_storage_validations
  spec.add_dependency "active_storage_validations", "~> 1.0"
  # https://github.com/rafaelsales/ulid
  spec.add_dependency "ulid", "~> 1.3"
  # https://github.com/ruby/csv
  spec.add_dependency "csv", "~> 3.3"
  # Seed Dump: A gem to dump data from your database to db/seeds.rb
  # https://github.com/rroblak/seed_dump
  spec.add_dependency "seed_dump", "~> 3.4"
  # Web Push notifications (VAPID support) — pushpad/web-push is the actively
  # maintained fork of zaru/webpush with native OpenSSL 3.0 support.
  spec.add_dependency "web-push", "~> 3.0"
end
