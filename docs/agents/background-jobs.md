# Framework-imposed config and background jobs

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (framework-imposed host app config, no job retries by default). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Framework-imposed host app config (`config/initializers/application_config.rb`)

Settings this gem sets unconditionally on every consuming app, with no per-app opt-out — see `GLOSSARY.md` for the "framework-imposed convention vs. app-owned choice" vocabulary and `docs/adr/0001-active-job-queue-adapter-is-framework-imposed.md` for the reasoning and full precedent list: `config.relative_url_root`, `config.assets.prefix` (only where the host has an asset pipeline), `config.active_storage.routes_prefix`, `config.action_mailer.delivery_method = :smtp` (production only since 3.19.0, #17: development and test keep the host's own), `config.action_cable.allowed_request_origins` (the app's own origin and its sibling subdomains, `FRONTEND_URL`'s, the local dev servers and the extra `ACTION_CABLE_ALLOWED_ORIGINS`, since 3.20.0/3.21.0, `docs/agents/action-cable.md`), and, until `thecore_background_jobs` 3.1, the production `config.active_job.queue_adapter` (now imposed there, see below).

### Background jobs belong to `thecore_background_jobs`

Since `thecore_background_jobs` 3.1 (thecore ADR 0017, Solid Queue replaces Sidekiq on release/3; this gem's #10) this gem sets nothing about jobs: the production queue adapter (`:solid_queue`), the queue names, the no-retries failure policy (`THECORE_JOB_RETRIES`, `THECORE_FAILED_JOBS_KEPT`), the generic failure logger and the failure hook (`ThecoreBackgroundJobs.on_job_failure`) are all there, documented in that gem's CLAUDE.md and `docs/adr/0001-failed-jobs-recorded-not-retried.md`. This gem only depends on `thecore_background_jobs ~> 3.1`; ADR 0001 and 0002 here carry the amendment. Never reference Sidekiq here.

Test: `test/initializers/job_handover_test.rb` checks that no shipped file mentions Sidekiq, that `JobFailurePolicy`/`DiscardedJobLogger` are no longer defined in this gem while `ThecoreBackgroundJobs::DiscardedJobLogger` is a registered failure handler, the gemspec requirement (`~> 3.1`), and, booting the dummy app in production in a child process, that the adapter is `:solid_queue`.
