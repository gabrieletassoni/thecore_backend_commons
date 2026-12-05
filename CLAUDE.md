# CLAUDE.md — thecore_backend_commons

Rails engine gem providing shared backend utilities for the Thecore ecosystem: ActionCable channels, SMTP helpers, application record concerns, and Web Push notification infrastructure.
It is the generic base gem the rest of the ecosystem depends on (`model_driven_api`, `thecore_ui_rails_admin`, `myapp`, …), public on RubyGems: `.github/workflows/gempush.yml` runs the test suite (PostgreSQL 15, Ruby 3.3, JUnit report kept as the `junit` artifact) on every push and pull request on `release/3`; on a push its `publish` job runs only when the tests are green, and only for a version in `lib/*/version.rb` with no tag yet: it pushes the gem to RubyGems, then tags it and creates the GitHub release with the JUnit report attached. If a rerun finds the version already on RubyGems (the tag push failed after the gem push), it skips the push and creates the tag and the release. A red test never publishes.

## Where things are

```
lib/thecore_backend_commons.rb   entry point: requires web-push, roo/roo-xls, thecore_background_jobs, solid_cable, smart_merge
lib/thecore_backend_commons/     SmtpConfig, SmtpTester, PushNotificationService, DefaultModuleRegistry, ActivityLog
app/models/                      PushSubscriber, PushMessage, concerns/time_zone_aware.rb
app/channels/                    ActivityLogChannel, PushNotificationChannel
app/jobs/                        PushDispatchJob
app/mailers/concerns/            SmtpDeliverable
config/initializers/             application_config.rb (framework-imposed config), concern_cable_connection.rb, default_module_registry.rb
lib/generators/                  thecore_backend_commons:install (writes the host's config/cable.yml)
db/migrate/                      push_subscribers / push_messages / solid_cable_messages migrations
test/dummy/                      PostgreSQL dummy app
docs/frontend/action-cable.md    contract for frontend developers (connecting, channels, messages)
docs/adr/  GLOSSARY.md  docs/agents/
```

## Read before working on…

| Topic | File |
| --- | --- |
| Entry point, lib modules, mailer concerns, SMTP settings | `docs/agents/architecture.md` |
| Web Push: PushSubscriber/PushMessage, PushNotificationChannel, PushDispatchJob, PushNotificationService, VAPID, migrations | `docs/agents/web-push.md` |
| Action Cable adapter (Solid Cable in the app's database, host `cable.yml`, install generator), ActivityLogChannel and record-change messages (`ActivityLog`), WebSocket connection authentication (JWT, m2m token) | `docs/agents/action-cable.md`; frontend contract: `docs/frontend/action-cable.md` |
| `TimeZoneAware` (`time_zone_aware` DSL) | `docs/agents/time-zone-aware.md` |
| `DefaultModuleRegistry` (default modules on every `ApplicationRecord` subclass) | `docs/agents/default-module-registry.md` |
| Framework-imposed host config; background jobs handed over to `thecore_background_jobs` | `docs/agents/background-jobs.md` |
| ATOM isolation: what downstream gems inject, no upward references | `docs/agents/atom-isolation.md` |
| Dummy app, test DB, stubs, `config.assets` convention for consumers | `docs/agents/test-infrastructure.md` |
| CodeQL, secret scanning, Dependabot | `docs/agents/security-scanning.md` |
| Tickets (GitHub Issues), triage labels, glossary/ADR layout | `docs/agents/issue-tracker.md`, `triage-labels.md`, `domain.md` |

When behaviour changes, update `CLAUDE.md` or the `docs/agents/` file it points to.

## Commands

```bash
# Run tests (from inside the submodule directory)
BUNDLE_GEMFILE=Gemfile RAILS_ENV=test bundle exec ruby -Itest -Ilib test/models/push_subscriber_test.rb

# Run all tests (as CI does; JUNIT_REPORT_DIR=tmp/junit also writes the JUnit XML).
# THECORE_BACKEND_COMMONS_TEST_DB (default thecore_backend_commons_test) names the test database,
# so parallel runs (one per branch) don't collide; create it once with db:create below.
bin/test

# Same suite on Rails 7.2.4 (best effort, not in CI); plain `bundle update rails` goes back to 8.1
RAILS_VERSION=7.2 bundle update rails && RAILS_VERSION=7.2 bin/test

# Bundle install
BUNDLE_GEMFILE=Gemfile bundle install

# One-time: create the Postgres test database (from test/dummy/)
BUNDLE_GEMFILE=../../Gemfile RAILS_ENV=test bundle exec bin/rails db:create
```

No need to unset `DATABASE_URL`: the dummy app's `config/boot.rb` rewrites its database name (see `docs/agents/test-infrastructure.md`).

## Rules

- **PostgreSQL only** for the dummy app and tests, never SQLite (this gem uses Postgres-specific SQL).
- **Dual support Rails 7.2/8.1** (host ADR 0033, private ticket 6089): the gemspec must resolve on both (`rails-i18n >= 7.0, < 9`), the `Gemfile` runs the suite on Rails 8.1 (the only line CI tests), and no 8.1-only API may be used. `RAILS_VERSION=7.2` is the best-effort check on 7.2.4.
- **No dependency on `model_driven_api` or `rails_admin`**, and never reference `::ModelDrivenApi` (it depends on this gem): `json_attrs` composition uses `ThecoreBackendCommons.smart_merge`. API serialization and RailsAdmin config are injected by those gems (`docs/agents/atom-isolation.md`).
- Engine migration versions share one `schema_migrations` table across the whole host app, so they must be **globally unique**, not just unique within this gem.
- **Background jobs are not configured here**: the production queue adapter, the failure policy (`THECORE_JOB_RETRIES`/`THECORE_FAILED_JOBS_KEPT`), the failure logger and the failure hook belong to `thecore_background_jobs` (`~> 3.1`, thecore ADR 0017). Never set `queue_adapter` or reference Sidekiq in this gem (`docs/agents/background-jobs.md`).
- `DefaultModuleRegistry` is installed from `config.to_prepare`, **not** `config.after_initialize` (which would miss eager-loaded subclasses in production). This gem's own model concerns go through it too (engine initializer `thecore_backend_commons.default_modules`, registered after every gem's config initializers): never include a concern into models with a post-boot scan of `ApplicationRecord.subclasses`. The one exception is the catch-up of classes defined before the hook, always through `DefaultModuleRegistry.apply_to(klass, only: mod)` (`docs/agents/default-module-registry.md`).
- The WebSocket JWT signature is always verified (`docs/agents/action-cable.md`).
- **Action Cable is Solid Cable on the app's own connection**: never add `connects_to`, a cable database or a Redis adapter, and never send a record-change message from inside a transaction that can roll back (`docs/agents/action-cable.md`).
- **A record-change message never carries a record or any attribute value**, and record-change messages stay off unless `action_cable.broadcast_record_changes` is on: the `messages` room has no per-user authorization (`docs/agents/action-cable.md`). Any change to a channel or message updates `docs/frontend/action-cable.md`.
- **Regenerating VAPID keys invalidates all existing PushSubscribers** — browsers must re-subscribe.
- Consuming gems' dummy apps stub `config.assets`; do **not** add a real `sprockets-rails` dependency for it.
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
