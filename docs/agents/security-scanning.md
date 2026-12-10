# CI, release and security scanning

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (CodeQL, secret scanning, Dependabot); CI rewritten for the ATOM CI line on 2026-12-06 (thecore_backend_commons#12). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## CI and release (`.github/workflows/gempush.yml`)

`.github/workflows/gempush.yml` is only a thin caller of the ATOM CI line, `gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` (thecore ADR 0011; the line's README on that branch is the reference). At every push and pull request, nightly (05:00 Europe/Rome, `schedule:`) and at release, the line runs:

- **lint**: rubocop and rubocop-rails at the versions pinned in the line's `ci/versions.yml`, on `.rubocop.yml`, which inherits the line's `ci/rubocop.yml`. `.rubocop_todo.yml` freezes the offences of 2026-12-06: new code may not add any, and nobody mass-autocorrects.
- **test**: `bin/rails db:create` in `test/dummy`, then `rake test` on PostgreSQL (no Redis), with SimpleCov line + branch coverage; it fails below `.coverage-floor.yml`, which is raised by hand only (after each Behaviour inventory seam lands).
- **security**: brakeman (blocking) and bundler-audit (blocking at release and nightly). Accepted findings go in `config/brakeman.ignore` (each with a note) or `.bundler-audit.yml` (each with an expiry and a note); there are none today.
- **sbom**: the gem SBOM (CycloneDX JSON 1.7) and its `.sha256`.
- **licences**: the licence gate on the SBOM (thecore ADR 0015), **blocking** since 3.18.0 (`licence-gate: blocking` in the caller): this gem declares MIT (`LICENSE`, thecore_backend_commons#8) and its last violation, `spreadsheet` (GPL-3.0, through `roo-xls`), left with `.xls` support (thecore_backend_commons#9). A runtime dependency outside the allowlist now fails CI and blocks the release.

Release: bump `lib/thecore_backend_commons/version.rb` (and `CHANGELOG.md`) and push to `release/3`. The line's publish job runs only on `release/3`, only when every job above is green and only for a version with no tag yet: it verifies the SBOM, pushes the gem to RubyGems.org, tags it and creates the GitHub release with the SBOM, its `.sha256` and the JUnit report attached. Then, in each host app, `bundle update thecore_backend_commons --conservative` and commit `Gemfile.lock` together with the moved submodule pointer.

The nightly is watched by the Nightly watcher (thecore ADR 0018): a red nightly becomes a "Nightly red" issue here.

## Security scanning

Configured in the GitHub repository settings, not in files:

- **CodeQL** default setup: report-only. Findings: Security → Code scanning.
- **Secret scanning with push protection**: a push containing a recognised secret is rejected. If it fires on a real secret, remove it from the commit and rotate the secret; never bypass it.
- **Dependabot alerts and security updates**, but no `dependabot.yml`, so no routine version-bump pull requests.

Blocking scans (brakeman, bundler-audit, licences) run in the ATOM CI line above. When a finding needs work, open a GitHub issue (see Agent skills in `CLAUDE.md`).
