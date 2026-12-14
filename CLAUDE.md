# CLAUDE.md — thecore_backend_commons

Rails engine gem providing shared backend utilities for the Thecore ecosystem: ActionCable channels, SMTP helpers, application record concerns, and Web Push notification infrastructure.
It is the generic base gem the rest of the ecosystem depends on (`model_driven_api`, `thecore_ui_rails_admin`, `myapp`, …), public on RubyGems, MIT (`LICENSE`). Its CI is the ATOM CI line `atom-ci/v3` (thecore ADR 0011): `.github/workflows/gempush.yml` is only a thin caller; lint, the Dummy app suite on PostgreSQL with a coverage floor, brakeman/bundler-audit, the gem SBOM and the licence report run at every push and PR, nightly and at release, and a version bump on `release/3` publishes only when all are green (`docs/agents/security-scanning.md`).

## Where things are

```
lib/thecore_backend_commons.rb   entry point: requires web-push, thecore_background_jobs, solid_cable, smart_merge (no spreadsheet reader since 3.19.0: never roo/roo-xls)
lib/thecore_backend_commons/     SmtpConfig, SmtpTester, PushNotificationService, DefaultModuleRegistry, ActivityLog
app/models/                      PushSubscriber, PushMessage, concerns/time_zone_aware.rb
app/channels/                    ActivityLogChannel, PushNotificationChannel
app/jobs/                        PushDispatchJob
app/mailers/concerns/            SmtpDeliverable
config/initializers/             application_config.rb (framework-imposed config), concern_cable_connection.rb, default_module_registry.rb
lib/generators/                  thecore_backend_commons:install (writes the host's config/cable.yml)
db/migrate/                      push_subscribers / push_messages (+ FK to push_subscribers) / solid_cable_messages migrations
lib/thecore_backend_commons/jwt_decoder.rb  JWT decoder extension point (ThecoreBackendCommons.jwt_decoder)
test/dummy/                      PostgreSQL Dummy app (declares only this ATOM; thecore_auth_commons' real User, built by migrations)
docs/BEHAVIOUR_INVENTORY.md      Behaviour inventory (thecore ADR 0013) and Optional integrations (ADR 0014)
docs/frontend/action-cable.md    contract for frontend developers (connecting, channels, messages)
docs/adr/  GLOSSARY.md  docs/agents/
```

## Read before working on…

| Topic | File |
| --- | --- |
| Entry point, lib modules, mailer concerns, SMTP settings | `docs/agents/architecture.md` |
| Web Push: PushSubscriber/PushMessage, PushNotificationChannel, PushDispatchJob, PushNotificationService, VAPID, migrations | `docs/agents/web-push.md` |
| Action Cable adapter (Solid Cable in the app's database, host `cable.yml`, install generator), allowed origins (`FRONTEND_URL`, local dev servers, `request.base_url`, extra `ACTION_CABLE_ALLOWED_ORIGINS`), ActivityLogChannel and record-change messages (`ActivityLog`, `broadcast_record_changes` class switch), WebSocket connection authentication (JWT decoder extension point, m2m tokens: `access_token_digest` and legacy `encrypted_access_token`, disconnect on lock) | `docs/agents/action-cable.md`; frontend contract: `docs/frontend/action-cable.md` |
| `TimeZoneAware` (`time_zone_aware` DSL) | `docs/agents/time-zone-aware.md` |
| `DefaultModuleRegistry` (default modules on every `ApplicationRecord` subclass) | `docs/agents/default-module-registry.md` |
| Framework-imposed host config; background jobs handed over to `thecore_background_jobs` | `docs/agents/background-jobs.md` |
| ATOM isolation: what downstream gems inject, no upward references | `docs/agents/atom-isolation.md` |
| Dummy app, test DB, stubs, `config.assets` for consumers | `docs/agents/test-infrastructure.md` |
| CI on the ATOM CI line, release, licence gate, CodeQL, secret scanning, Dependabot | `docs/agents/security-scanning.md` |
| What this ATOM does (seams, entries), Optional integrations A-D | `docs/BEHAVIOUR_INVENTORY.md` |
| Tickets (GitHub Issues), triage labels, glossary/ADR layout | `docs/agents/issue-tracker.md`, `triage-labels.md`, `domain.md` |

When behaviour changes, update `CLAUDE.md` or the `docs/agents/` file it points to.

## Commands

```bash
bundle install
# THECORE_BACKEND_COMMONS_TEST_DB (default thecore_backend_commons_test) names the test database, so
# parallel runs (one per branch) don't collide. The test helper creates and migrates it (no schema.rb).
# The whole suite, as the ATOM CI line runs it (JUNIT_REPORT_DIR=tmp/junit also writes the JUnit XML)
bundle exec rake test
# One file
bin/test test/models/push_subscriber_test.rb
```

No need to unset `DATABASE_URL`: the dummy app's `config/boot.rb` rewrites its database name (see `docs/agents/test-infrastructure.md`).

## Rules

- **PostgreSQL only** for the dummy app and tests, never SQLite (this gem uses Postgres-specific SQL).
- **Rails 8.1 only** (`rails >= 8.1, < 8.2` in the gemspec, thecore ADR 0012). Every runtime dependency is in the gemspec, the `Gemfile` holds only `gemspec` and the dev/test gems, `Gemfile.lock` is never committed: the Dummy app declares only this ATOM, so a missing dependency fails the suite.
- **No code for a gem outside the gemspec's dependency closure** (thecore ADR 0014): a guard on such a constant is classified A-D in `docs/BEHAVIOUR_INVENTORY.md`. New behaviour starts as `confirmed` inventory entries, with tests named after them, in the same commit as the code (thecore ADR 0013).
- **No dependency on `model_driven_api` or `rails_admin`**, and never reference `::ModelDrivenApi` (it depends on this gem): `json_attrs` composition uses `ThecoreBackendCommons.smart_merge`. API serialization and RailsAdmin config are injected by those gems (`docs/agents/atom-isolation.md`).
- Engine migration versions share one `schema_migrations` table across the whole host app, so they must be **globally unique**, not just unique within this gem.
- **Background jobs are not configured here**: the production queue adapter, the failure policy (`THECORE_JOB_RETRIES`/`THECORE_FAILED_JOBS_KEPT`), the failure logger and the failure hook belong to `thecore_background_jobs` (`~> 3.1`, thecore ADR 0017). Never set `queue_adapter` or reference Sidekiq in this gem (`docs/agents/background-jobs.md`).
- `DefaultModuleRegistry` is installed from `config.to_prepare`, **not** `config.after_initialize` (which would miss eager-loaded subclasses in production). This gem's own model concerns go through it too (engine initializer `thecore_backend_commons.default_modules`, registered after every gem's config initializers): never include a concern into models with a post-boot scan of `ApplicationRecord.subclasses`. The one exception is the catch-up of classes defined before the hook, always through `DefaultModuleRegistry.apply_to(klass, only: mod)` (`docs/agents/default-module-registry.md`).
- The WebSocket JWT signature is always verified, by the decoder registered in `ThecoreBackendCommons.jwt_decoder` (default HS256 verify; model_driven_api registers its own): never probe `::JsonWebToken` (`docs/agents/action-cable.md`).
- **Action Cable is Solid Cable on the app's own connection**: never add `connects_to`, a cable database or a Redis adapter, and never send a record-change message from inside a transaction that can roll back (`docs/agents/action-cable.md`).
- **A record-change message never carries a record or any attribute value**, and record-change messages stay off unless `action_cable.broadcast_record_changes` is on: the `messages` room has no per-user authorization and is this gem's alone (no other ATOM broadcasts there, BC-027) (`docs/agents/action-cable.md`). Any change to a channel or message updates `docs/frontend/action-cable.md`.
- **WebSocket origins are not wide open, and configure themselves**: the app's own origin (also as Rails' `request.base_url` behind a proxy), sibling subdomains of the backend's host on its scheme (dot boundary; none for an IP, a single-label host or a TLD parent), the origins of `FRONTEND_URL` (one or a comma list), the local dev servers (`localhost`/`127.0.0.1` on 5173, 3000, 8080), `file://`, no Origin, plus the extra origins in `ACTION_CABLE_ALLOWED_ORIGINS` (only additive, never required) (BC-074, BC-085..BC-089); never add regexps matching any `http(s)://` origin back.
- **Regenerating VAPID keys invalidates all existing PushSubscribers** — browsers must re-subscribe.
- The asset pipeline is a host contract: `config.assets.prefix` is set only where `config.assets` exists; never declare `sprockets-rails` or `propshaft` (`docs/agents/test-infrastructure.md`).
- Secret scanning push protection: if it fires on a real secret, remove it from the commit and rotate the secret; never bypass it.

## Agent skills

### Issue tracker

Tasks, issues, bugs, tickets and specs for this repository live **only** in its GitHub Issues
(`gabrieletassoni/thecore_backend_commons`), handled with the `gh` CLI. See `docs/agents/issue-tracker.md`.

**Mandatory rule.** Whenever a skill or development work creates, reads, updates, comments on,
assigns, blocks or closes a task, issue, bug, ticket or spec (for example /to-tickets, /to-spec,
/triage, /wayfinder, /implement, /diagnosing-bugs, /code-review, closing a piece of work, a bug found
during a session), do it in this repository's GitHub Issues following `docs/agents/issue-tracker.md`.
Never use private tracker, `.scratch/` or local Markdown files as a tracker: private tracker is only for the repositories
on Bancolini's GitLab. `#123` means a GitHub issue number of this repository. If `gh` doesn't work,
stop and say so instead of falling back to another tracker.

### Triage labels

The five canonical triage roles map to GitHub labels with the same name (`needs-triage`,
`needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily when the first
term or decision is resolved. See `docs/agents/domain.md`.

### Skills

Matt Pocock's skills come from the `mattpocock-skills` Claude Code plugin installed on the
developer's **host** (`claude plugins install mattpocock-skills`, official marketplace), never
vendored here: no `.agents/skills/`, `.claude/commands/` or `skills-lock.json`. Its `ask-matt` skill
maps how the skills connect.
