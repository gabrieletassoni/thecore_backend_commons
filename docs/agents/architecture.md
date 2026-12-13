# Architecture

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (entry point, mailer concerns, lib modules, SMTP settings). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Entry point

`lib/thecore_backend_commons.rb` — requires all dependencies including `web-push` (for VAPID push notifications) and `roo` (spreadsheet import, used by the spot items importer). Only `.xlsx` and `.csv` are supported: `.xls` was dropped in 3.18.0 together with `roo-xls`, whose `spreadsheet` gem is GPL-3.0 (thecore_backend_commons#9, maintainer decision 2026-12-07); never add `roo-xls` back, and opening an `.xls` with `Roo::Spreadsheet.open` raises `ArgumentError`. roo is `~> 3.0` since 3.9.0 so the bundle can take rubyzip >= 3.4 (CVE-2026-85396). `test/lib/spreadsheet_import_test.rb` checks `.xlsx`/`.csv` parsing and the `.xls` refusal; `test/gemspec_test.rb` that neither `roo-xls` nor `spreadsheet` is a dependency.

## Mailer concerns

**`SmtpDeliverable`** (`app/mailers/concerns/smtp_deliverable.rb`):
Include in ActionMailer subclasses to configure SMTP from `ThecoreSettings` at send time (no restart needed).

## Lib

**`ThecoreBackendCommons::SmtpConfig`** — reads SMTP settings from `ThecoreSettings` (ns: `:smtp`).
**`ThecoreBackendCommons::SmtpTester`** — sends a test email; callable via `SmtpTester.call("me@example.com")` (recipient required; problems print `ERROR: …` and return `false`; subject and body use `main.app_name`; sender `smtp.from`, else `smtp.user_name`, else `noreply@localhost`).
**`ThecoreBackendCommons::ActivityLog`** — record-change messages on the `messages` Action Cable room: the setting `action_cable.broadcast_record_changes` (off by default, cached per process) and the message shape (never the record). See `docs/agents/action-cable.md`; frontend contract in `docs/frontend/action-cable.md`.

## SMTP settings (ns: `:smtp`)

`address`, `port`, `domain`, `user_name`, `password`, `authentication`, `enable_starttls_auto`, `from`, all seeded blank. `smtp.delivery_method` is no longer seeded (3.19.0, #15: nothing reads it; existing rows are left alone). `SmtpConfig.delivery_options`: port blank or non-numeric → 587, 465 → SMTPS (`tls: true`, no STARTTLS); `authentication` downcased, `none`/blank → no credentials; STARTTLS off for `false`/`f`/`0`/`no`/`off`/`n`; every string stripped except the password (BC-046..BC-050).
