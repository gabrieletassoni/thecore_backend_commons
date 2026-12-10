# Behaviour inventory: thecore_backend_commons

- **ATOM**: thecore_backend_commons, release line 3 (3.18.0)
- **Last full audit**: none
- **Seams**: WebSocket connection authentication (not drafted) · Record-change messages (not drafted) · Web Push (not drafted) · Solid Cable adapter and install generator (not drafted) · SMTP settings and tester (not drafted) · Time zone aware attributes (not drafted) · Default modules and base record concern (not drafted) · Framework-imposed host config (not drafted) · Spreadsheet import (not drafted)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `BC-`, to
confirm with the first draft). Inventory, tests and code change in the same commit.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_backend_commons#12, 2026-12-06) per thecore ADR 0014.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `config/initializers/concern_cable_connection.rb` `defined?(::JsonWebToken)` (model_driven_api), until 3.16 | WebSocket connection authentication | B | replaced by the JWT decoder extension point `ThecoreBackendCommons.jwt_decoder` (`lib/thecore_backend_commons/jwt_decoder.rb`, default HS256 verify); default and registered decoder tested here; model_driven_api registers its `JsonWebToken.decode` in its Phase A (model_driven_api#9), released and taken by the hosts as a pair |
| `config/initializers/concern_cable_connection.rb:29` `User.column_names.include?("encrypted_access_token")` | WebSocket connection authentication | C | host contract: the m2m token column (thecore-example-overrides' migration, bcrypt digest); the Dummy app's `users` has none, the connection test adds it; present and absent cases tested |
| `config/initializers/application_config.rb:5` `Rails.application.config.respond_to?(:assets)` | Framework-imposed host config | C | host contract: the host's asset pipeline (Sprockets for RailsAdmin, or none), no asset gem declared (thecore_generators#30); present and absent cases tested in `test/initializers/application_config_test.rb` |
| `config/initializers/after_initialize.rb:5` `ApplicationCable::Connection` (unguarded: the host must define it) | WebSocket connection authentication | C | host contract: the host's `ApplicationCable::Connection`, into which `CableConnectionConcern` is included; the Dummy app's `test/dummy/app/channels/application_cable/connection.rb` |
| `config.assets` stub in `test/dummy/config/application.rb` | (thecore_background_jobs' jobs monitor) | C | host contract: the host's asset pipeline, which Mission Control - Jobs configures unguarded at boot; settled by thecore_background_jobs (its Jobs monitor draft, open question 6) |

Not integrations: `TimeZoneAware`'s `respond_to?(:json_attrs)` (a class attribute this gem's own
`BaseApplicationRecordConcern` also defines), and the constants of the dependency closure named
unguarded (`ThecoreSettings`/`::Settings`, `CanCan::Ability`, `User`, `BCrypt`, `JWT`, `Roo`).
No dead branch (kind D) was found.
