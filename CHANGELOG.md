# Changelog

## [3.21.1] - 2026-12-23

### Fixed
- After a development code reload the host's `ApplicationCable::Connection` keeps `CableConnectionConcern` (#46, BC-090): before, WebSockets lost their authentication (`current_user`) until the server restarted. It is included from `to_prepare`. Test and production never reload.

## [3.21.0] - 2026-12-14

### Changed
- **WebSocket origins: sibling frontends with no configuration** (#45, BC-088): the WebSocket also accepts any origin on the backend's scheme whose host is a subdomain of the backend host's parent domain (the host minus its first label, on a dot boundary, as Rails' `request.host` gives it): backend `api.labs.example.com` → `https://*.labs.example.com`. Not for a backend reached by IP address, a single-label host or a host whose parent is a TLD. Look-alikes (`xlabs.example.com`, `planner.labs.example.com.attacker.io`) are refused. A frontend on another domain still goes in `FRONTEND_URL` or `ACTION_CABLE_ALLOWED_ORIGINS`.
- **`FRONTEND_URL` may be a comma-separated list** (#45, BC-089).
- **Hosts:** `ACTION_CABLE_ALLOWED_ORIGINS` can go wherever all its origins are siblings of the backend, `FRONTEND_URL` or the localhost dev servers.

## [3.20.0] - 2026-12-14

### Changed
- **WebSocket origins configure themselves** (#44, BC-074, BC-085..BC-087): besides the backend's own origin, no `Origin` and `file://`, the WebSocket now accepts by default the origin of **`FRONTEND_URL`** (`scheme://host[:port]`; blank or invalid: ignored with a warning at boot), the local frontend dev servers (`http://localhost:5173`, `:3000`, `:8080` and the `127.0.0.1` equivalents) and, behind a reverse proxy, the origin Rails' `request.base_url` gives (`X-Forwarded-Proto`/`X-Forwarded-Host`, as Rails already reads them). **`ACTION_CABLE_ALLOWED_ORIGINS` is now only additive** (extra frontends, e.g. a second subdomain) and never required; existing values keep working. **Hosts:** drop the variable where it only repeats `FRONTEND_URL` and the localhost dev servers; keep the extra origins.

## [3.19.0] - 2026-12-13

Phase B of the ATOM test standard (thecore#43): every entry of `docs/BEHAVIOUR_INVENTORY.md` is
`confirmed` with a test named after it; the maintainer's decisions of 2026-12-13 land below.

### Security
- **WebSocket origins** (#21, BC-074): `config.action_cable.allowed_request_origins` is no longer every `http(s)://` origin. Accepted: the backend's own origin (`allow_same_origin_as_host`), no `Origin`, `file://`, plus the exact origins listed, comma-separated, in the new env var **`ACTION_CABLE_ALLOWED_ORIGINS`** (e.g. `https://app.example.com,http://localhost:5173`). **Hosts:** a frontend served from another origin (host, subdomain or port) must be listed, or its WebSocket is refused (`Request origin not allowed`). Behind a TLS-terminating proxy `X-Forwarded-Proto` must reach the app for the same-origin check.
- Default JWT decoder (only where no decoder is registered; model_driven_api registers its own) requires `exp` and verifies with `Rails.application.secret_key_base` (#18, BC-012, BC-013).
- Locking a user disconnects their open WebSockets (#20, BC-015).
- M2M tokens on the WebSocket follow REST's rules (thecore-example-overrides): `users.access_token_digest` (SHA-256, indexed lookup), else the legacy bcrypt `encrypted_access_token`, which moves to the digest once accepted; a token containing a dot skips the m2m step; a corrupt bcrypt hash skips only its user (#19, #43, BC-008..BC-011). Before, a token moved to the digest by its first REST use was refused on the WebSocket.
- `PushNotificationChannel` compares `user_id` as strings (#30, BC-039).

### Changed
- Record-change messages: class attribute `broadcast_record_changes` (default `true`, inherited; `false` for `User`, `Role` and their subclasses) (#22, BC-024); only a failed `save`/`save!` announces `valid: false`, a bare `valid?` nothing (#23, BC-021); the `messages` room is this gem's alone (#24, BC-027: thecore_tcp_debug 3.2.0 and thecore-tracker-tracks 3.7.0 have their own channels).
- Web Push: `PushNotificationService.dispatch` sends the Web Push payload on the subscriber's Action Cable stream after every attempt through the new `PushNotificationChannel.broadcast_message`; Action Cable's own `broadcast_to` is no longer overridden (#25, BC-040). `PushDispatchJob` raises `PushDispatchJob::NotDelivered` when a push failed (recorded by thecore_background_jobs), `dispatch` skips expired subscribers (#29, BC-035, BC-037). VAPID subject falls back to `smtp.from`; a blank/invalid `max_messages_per_subscriber` means 500 instead of 0 (#27, BC-033, BC-036). A destroyed user's sent messages stay with their recipients (`dependent: :nullify`) (#28, BC-030, BC-032). Reseeding with a blank `vapid.public_key` writes a matching new pair (#26, BC-041).
- SMTP: blank/non-numeric port → 587; authentication downcased; `off`/`n` disable STARTTLS; the password is never stripped; `smtp.delivery_method` no longer seeded (#15). `SmtpTester` needs a recipient (no `myapp.default_email`), prints `ERROR: …` instead of raising, uses `main.app_name`, sender `smtp.from` → `smtp.user_name` → `noreply@localhost` (#16). **`delivery_method = :smtp` is imposed only in production** (#17, BC-051, BC-073): development and test keep the host's own. **Hosts:** tests relying on `:smtp` in test must change (MyApp ACME `test/integration/pdf_custom_action_authorization_test.rb:74`).
- Time zones: `<field>_time_zone` accepts only IANA identifiers (#31, BC-056; Labs had only IANA values); `TimeZoneAware.server_time_zone` reads `main.time_zone` directly with a 60 s cache (#32, BC-058).
- Gemspec floors `thecore_auth_commons ~> 3.14`, `thecore_settings ~> 3.7` (#13).

### Added
- Migration `20261213000001`: deletes orphan `push_messages`, then adds the foreign key `push_messages.push_subscriber_id → push_subscribers ON DELETE CASCADE` (#28, BC-031). **Hosts:** `bin/rails db:migrate`.

### Removed
- Dependencies `roo` (#34), `ostruct`, `csv`, `ulid`, `seed_dump`, `http_accept_language`, `active_storage_validations` (#33): each user declares its own (model_driven_api 3.24.1, zpl_management 3.4.1, thecore_download_documents, thecore-example-items-importer). myapp uses `CSV` without declaring `csv` (default gem on Ruby 3.3, with a warning).
- `Integer#to_tiered_times`, `String#likeize`, `String#to_bool`, `NilClass#to_bool`, the `tiered_times` locale keys, `Abilities::ThecoreBackendCommons` and the no-op `active_storage.configure :Disk` line (#14).

### Tests
- The Dummy app uses thecore_auth_commons' real `User`, its database built from the engines' migrations (no `schema.rb`), Action Text loaded for real (#35, #41). Coverage floor raised to line 99.0 / branch 98.5.

## [3.18.0] - 2026-12-10

### Removed
- **`.xls` (Excel 97-2003) support and the `roo-xls` dependency** (thecore_backend_commons#9, maintainer decision 2026-12-07): `roo-xls` brought `spreadsheet`, GPL-3.0, which the licence gate refuses. Spreadsheets are read with `roo` alone, `.xlsx` and `.csv` only; `Roo::Spreadsheet.open` on an `.xls` now raises `ArgumentError` ("Can't detect the type of …"), and `Roo::Excel`/`Spreadsheet` are no longer loaded. **Hosts:** any code reading `.xls` must move to `.xlsx` (thecore-example-items-importer already did in 3.5.0, private ticket 6502); a host that still needs `roo-xls` must declare it itself and accept its licence.

### Changed
- The licence gate of the ATOM CI line is **blocking** (`licence-gate: blocking`): with `spreadsheet` gone this gem has no licence violation left.

## [3.17.0] - 2026-12-06

### Changed
- On the ATOM CI line `atom-ci/v3` (thecore_backend_commons#12, thecore ADR 0011-0016): lint (rubocop on the shared base, offences frozen in `.rubocop_todo.yml` on 2026-12-06), the Dummy app suite on PostgreSQL with a SimpleCov floor (`.coverage-floor.yml`), brakeman and bundler-audit, the gem SBOM (CycloneDX, attached to this GitHub release with its `.sha256`) and the licence report (report-only until thecore_backend_commons#9, `spreadsheet` GPL-3.0 through `roo-xls`, is settled), at every push, at release and nightly. Replaces the old test-and-publish workflow.
- The gemspec declares `rails >= 8.1, < 8.2`: Rails 7.2 is no longer supported (every release/3 host is on Rails 8.1); `rails-i18n ~> 8.0`. `jwt` and `thecore_settings ~> 3.1`, used directly, are now declared (hosts already had both). The Gemfile holds only `gemspec` and the dev/test gems.
- **WebSocket JWT: the `::JsonWebToken` probe is replaced by the JWT decoder extension point** `ThecoreBackendCommons.jwt_decoder` (Optional integration kind B, thecore ADR 0014): a callable taking the token and returning the verified payload, or raising. Default: HS256 verify with `secret_key_base` (as before without model_driven_api). `ThecoreBackendCommons.decode_jwt(token)` returns the payload with indifferent access, or nil. The private `CableConnectionConcern#decode_verified_jwt` is gone. **Hosts:** take this release together with the model_driven_api release that registers its `JsonWebToken` decoder (model_driven_api#9); with an older model_driven_api the WebSocket falls back to the default and loses its single-session (`UsedToken`) and `SECRET_KEY_BASE_PREVIOUS` checks.
- `config.assets.prefix` is set only where the host has an asset pipeline (`config.assets` exists): an app without Sprockets or Propshaft no longer fails at boot (thecore_generators#30). No asset gem is declared: the pipeline is the host's choice.

### Added
- The MIT licence: `LICENSE` and `spec.license = "MIT"` (thecore_backend_commons#8).
- `docs/BEHAVIOUR_INVENTORY.md`, empty, with the classification of the optional integrations (thecore ADR 0014).

## [3.16.0] - 2026-12-05

### Added
- **Action Cable on Solid Cable in the app's own database** (#11, thecore ADR 0017 stage 2: Redis out). Depends on `solid_cable ~> 4.1` (MIT; 4.1.0 at the time), required by the entry point. Its table ships as `db/migrate/20261205000001_create_solid_cable_tables.rb`, added to the host's migration paths like this gem's other migrations: same connection as the app, no `connects_to`, no second database, no `database.yml` change. A broadcast from the web process and one from the job worker reach the same subscribers.
- `bin/rails generate thecore_backend_commons:install` writes the host's `config/cable.yml` (always overwriting it): production `solid_cable` with `polling_interval: 0.1.seconds` and `message_retention: 1.day`, development `async`, test `test`.

### Fixed
- **`valid: false` is sent after the transaction around the invalid save has ended** (#11): it was broadcast from `after_validation`, inside the save's transaction, which always ends in a ROLLBACK; with Solid Cable writing on the caller's connection (solid_cable < 4.1) the message was rolled back with it. It now leaves after that rollback, or after the caller's outer transaction commits or rolls back, once. Message shape and channels (`ActivityLogChannel`, `PushNotificationChannel`) unchanged.
- `PushDispatchJob` takes its queue from `ThecoreBackgroundJobs.queue_name(:default)` at each enqueue. Without `COMPOSE_PROJECT_NAME` it used to land on `default_default`, which the Solid Queue worker never polls (it polls `notset_default`).

### Upgrade notes (host steps)
1. `bin/rails generate thecore_backend_commons:install`, or write `config/cable.yml` by hand:
   ```yaml
   development:
     adapter: async

   test:
     adapter: test

   production:
     adapter: solid_cable
     polling_interval: 0.1.seconds
     message_retention: 1.day
   ```
   Drop any `channel_prefix`, `url`/`REDIS_URL` or `connects_to` from it.
2. `bin/rails db:migrate` (creates `solid_cable_messages`; commit the updated `db/schema.rb`).
3. Keep the database pool a couple of connections above the web server's threads (solid_cable's writer and listener threads borrow one each, briefly).
4. Drop the host's `redis` gem once `thecore_auth_commons` with #11 (failed-login limit off Redis) ships too; nothing in this gem needs it.


## [3.15.0] - 2026-12-05

### Removed (upgrade notes)
- **Background jobs are handed over to `thecore_background_jobs` 3.1** (#10, thecore ADR 0017: Solid Queue replaces Sidekiq on release/3). Gone from this gem: the production `queue_adapter = :sidekiq` line in `config/initializers/application_config.rb`, `config/initializers/sidekiq.rb`, `ThecoreBackendCommons::JobFailurePolicy` and `ThecoreBackendCommons::DiscardedJobLogger` (now `ThecoreBackgroundJobs::JobFailurePolicy` and `ThecoreBackgroundJobs::DiscardedJobLogger`). `THECORE_JOB_RETRIES` and `THECORE_FAILED_JOBS_KEPT` keep working, read by `thecore_background_jobs`. An app that appended Sidekiq death handlers registers them with `ThecoreBackgroundJobs.on_job_failure(handler)` (`handler.call(failure)`); `sidekiq_options retry: N` no longer exists. Must be released together with `thecore_background_jobs` 3.1.

### Changed
- Depends on `thecore_background_jobs ~> 3.1` (was `~> 3.0`).
- ADR 0001 and 0002 amended to point at thecore ADR 0017 and the new owner.
- The dummy app's test database name comes from `THECORE_BACKEND_COMMONS_TEST_DB` (default `thecore_backend_commons_test`), so parallel runs use their own databases. CI no longer starts a Redis service.

## [3.14.0] - 2026-11-30

### Fixed
- **`BaseApplicationRecordConcern` and `ThecoreBackendCommonsUserConcern` reach every model as it is defined** (#7), through `DefaultModuleRegistry`, instead of a post-boot scan of `ApplicationRecord.subclasses` that only reached the models already loaded. An app now behaves the same with or without eager loading: in development and in local test runs, models get rich content, assets, record-change messages and the default `json_attrs` methods, as they always did in production.

### Changed (upgrade notes)
- The two concerns are registered after every other gem's default modules (engine initializer `thecore_backend_commons.default_modules`), so they still merge on top of a default that sets `json_attrs` without merging (model_driven_api's). Models already defined during boot get them at once.
- A model's own `Api::*` concern now runs after the defaults, not before: a concern that assigns `json_attrs` without merging (for instance `self.json_attrs = nil` from old generated templates) is no longer topped up with `assets_paths`/`rich_content_html`; the default methods come first in `methods`.
- With `load_defaults` below 7.1 (reverse `after_commit` order), the concern's `after_commit` callbacks (`manage_assets`, `message_ok`) run after the model's own instead of before.
- Local test suites of host apps now run every model with the concern even without `CI`/eager loading: run yours before upgrading.

### Added
- `DefaultModuleRegistry.apply_to(klass, only: mod)` applies just one registered module (honouring its `applies_to`): the catch-up for classes defined before the hook, without re-running other gems' defaults after a class body.

## [3.13.1] - 2026-11-30

### Fixed
- **A record-change message that cannot be sent no longer fails the save, destroy or validation that triggered it** (#6). Until now an exception from Action Cable (adapter missing, Redis down or unreachable) reached the caller after the transaction had committed: the record was saved or deleted but the request failed, and code after the `save`/`destroy` never ran. `ThecoreBackendCommons::ActivityLog.broadcast` now logs it (model, id, exception class) and reports it to `Rails.error` as handled.

## [3.13.0] - 2026-11-30

### Changed
- **Record-change messages are off by default** (`ActivityLogChannel`, `messages` room): an installation turns them on with the setting `action_cable.broadcast_record_changes` = `true` (seeded `false`). When off, `ActivityLogChannel` rejects subscriptions and the model callbacks send nothing.
- **A record-change message no longer carries the record**: it is `{topic, action, class, id, success, valid, errors}`. Clients that need the data read it through the REST API, where each user's permissions apply. Anyone reading `message.record` must switch to a REST read before turning the messages on.
- `ActivityLogChannel#receive` answers a client's `subscriptions` message to that client only, no longer to the whole room.

### Fixed
- A failed validation's record-change message reports `action` `create` (new record) or `update`; it reported `destroy`.

### Added
- `ThecoreBackendCommons::ActivityLog` (setting lookup cached for 60 seconds per process and forgotten at once in the process that saves the setting, message shape) and a frontend guide, `docs/frontend/action-cable.md`.

## [3.11.0] - 2026-11-24

### Changed
- **Dual support Rails 7.2/8.1** (private ticket 6089): `rails-i18n >= 7.0, < 9` (was `~> 7.0`, whose 7.x releases require `railties < 8`), so the same 3.x bundle resolves on Rails 7.2.4 (rails-i18n 7.0.x) and on Rails 8.1.4.1 (rails-i18n 8.x). The test suite and its CI now run on Rails 8.1 (`~> 8.1, >= 8.1.4.1`, minitest 5); `RAILS_VERSION=7.2` runs the same suite on 7.2.4 locally (best effort, not in CI). No 8.1-only API is used.

## [3.10.0] - 2026-11-09

### Changed
- **No background job is retried by default** (`config/initializers/sidekiq.rb`): `Sidekiq.default_job_options["retry"] = false` on every app (`THECORE_JOB_RETRIES` changes it). A failed job is kept in neither the retry set nor the Dead Set. A job that must be retried sets its own `sidekiq_options retry: N`. See `docs/adr/0002-no-job-retries-failures-logged.md`.
- **At most one failed job kept in Redis** (`config/initializers/sidekiq.rb`): `Sidekiq.failures_max_count = 1` by default (was `sidekiq-failures`' default 1000). `sidekiq-failures`, loaded by `thecore_background_jobs`, stores each failed job's full payload, arguments included, in the Redis `failed` set; it now keeps only the latest, still shown in the Failures tab. Every failure is still logged by the death handler. `test/initializers/sidekiq_server_boot_test.rb` checks on a real Redis that two failures leave only the latest in `failed`, and that a failing ActiveJob and a failing mail job, processed by Sidekiq's real `Processor`, each run exactly once with nothing left in the retry, schedule or dead sets.

### Added
- **`THECORE_JOB_RETRIES` and `THECORE_FAILED_JOBS_KEPT`** (`ThecoreBackendCommons::JobFailurePolicy`): an installation changes the app-wide retry count (default 0) and the number of failed jobs kept in Redis (default 1) from the container environment; any value that isn't a valid whole number refuses to boot. A job class still overrides the retry count with `sidekiq_options retry: N`. Documented in the README, CLAUDE.md and ADR 0002, with a warning that ActiveJob's `retry_on` retries independently of Sidekiq.
- **`ThecoreBackendCommons::DiscardedJobLogger`**, registered as Sidekiq death handler: logs each failed job's class (or `Mailer#action`), queue, jid and error to the Rails log, never its arguments. Apps can append their own handlers next to it. `test/initializers/sidekiq_server_boot_test.rb` boots the dummy app as a Sidekiq server in a child process.

## [3.9.0] - 2026-10-28

### Changed
- **`roo ~> 3.0` and `roo-xls ~> 2.0`** (were `~> 2.9`/`~> 1.2`). roo 2.x pinned `rubyzip < 3.0`, and rubyzip 2.4.1 has a High path traversal (CVE-2026-85396, GHSA-47m2-wp7j-p9vc) fixed only in `>= 3.4.0`; roo 3 moves to rubyzip 3. roo 4 is not taken yet because roo-xls 2.0 still requires `roo < 4`. `Roo::Spreadsheet.open(...).sheet(0).parse(headers: true, clean: true)` (what the spot items importer calls) returns the same rows on both versions for `.xlsx` and `.xls`: `test/lib/spreadsheet_import_test.rb`.

## [3.5.1] - 2026-09-08

### Fixed
- Pinned `json < 3.0` in the dev `Gemfile` — json 3.0+ turns ActiveSupport's `quirks_mode:` `JSON.generate` option into a hard `ArgumentError` under Rails 7.2 (test/dev tooling only, does not affect the published gem). Added a "Convention for any gem consuming this one" note to CLAUDE.md pointing any future gem hitting the `config.assets` boot crash at the existing stub pattern instead of a real `sprockets-rails` dependency.

## [3.4.0] - 2026-06-30

### Added
- **`PushDispatchJob`** (`app/jobs/push_dispatch_job.rb`) — ActiveJob for async Web Push dispatch. Loads a `PushMessage` by id, calls `ThecoreBackendCommons::PushNotificationService.dispatch(subscriber, message)`. Queue: `"#{ENV.fetch('COMPOSE_PROJECT_NAME', 'default')}_default"`. Enqueued by `Endpoints::PushSubscriber#send_push` (bulk path) and `#broadcast_push` — one job per subscriber.

## [3.5.0] - 2026-09-02

### Added
- **`ThecoreBackendCommons::DefaultModuleRegistry`** (`lib/thecore_backend_commons/default_module_registry.rb`) — shared `ApplicationRecord.inherited` hook other gems register default modules into, so behavior lands on every subclass as it's defined instead of each gem independently patching `inherited` or scanning `ApplicationRecord.subclasses` post-boot (which misses classes not yet autoloaded in development). Installed from `config.to_prepare` (before `eager_load!`), idempotent across class reloads, excludes abstract/STI classes. See CLAUDE.md for full detail; `model_driven_api`'s `ModelDrivenApiDefaultJsonAttrs` and `thecore_ui_rails_admin`'s `ThecoreUiRailsAdminDefaultNavigationConcern` are its first two registrants.

### Changed
- **Replaced `webpush` (abandoned, last release 2020) with `web-push ~> 3.0`** (pushpad fork, actively maintained, native OpenSSL 3.0 support). All `Webpush` references updated to `WebPush`. No monkey-patch needed — web-push 3.x handles OpenSSL 3.0 natively. Required bumping `jwt` dependency to `>= 2.4` in `model_driven_api` (web-push 3.x requires jwt ~> 3.0; jwt 3.x is backward compatible with existing `JWT.encode`/`JWT.decode` usage).

### Added
- `PushNotificationChannel` ActionCable channel (`app/channels/push_notification_channel.rb`) — real-time push notification delivery; supports subscription by `subscriber_id` (single subscriber room) or `user_id` (all active subscriber rooms); class method `broadcast_to(subscriber, message)` for server-side broadcast
- `PushMessage` model (`belongs_to :push_subscriber`, validates `title` and `body` presence) with fields `title`, `body`, `url`, `icon`, `sent_at`, `received_at`, `read_at`
- Migration `create_push_messages` (`push_subscriber_id` FK, index on `push_subscriber_id`)
- `PushSubscriber` now `has_many :push_messages, dependent: :destroy`
- `ThecoreBackendCommons::PushNotificationService` — dispatches Web Push via `Webpush.payload_send`, sets `message.sent_at` on success, calls `subscriber.expire!` on expired/invalid subscription errors, prunes oldest messages per subscriber when count exceeds `vapid.max_messages_per_subscriber` limit (default 500)
- Dummy test schema includes `thecore_settings` table to support real ThecoreSettings records in tests
- `PushSubscriber` model with `active` scope, `subscribe_for` upsert class method, and `expire!` instance method for VAPID Web Push subscription management
- Migration `create_push_subscribers` (`endpoint` unique index, `user_id` FK, `p256dh`, `auth`, `user_agent`, `expired_at`)
- `webpush` gem dependency for VAPID protocol support
- VAPID ThecoreSettings seeds (`vapid.public_key`, `vapid.private_key`, `vapid.contact_email`, `vapid.max_messages_per_subscriber`)
- CLAUDE.md documenting architecture, test infrastructure, and ThecoreSettings keys
- Test infrastructure for the dummy app: `ModelDrivenApi` stub, `action_mailbox`/`assets` config stubs, `User`/`Ability` model stubs, `has_rich_text` stub
