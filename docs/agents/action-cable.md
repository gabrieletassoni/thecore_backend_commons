# ActionCable

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (ActivityLogChannel, WebSocket connection authentication). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Adapter: Solid Cable in the app's own database (#11, thecore ADR 0017 stage 2)

Action Cable runs on **Solid Cable** (`solid_cable ~> 4.1`, MIT, a dependency required by
`lib/thecore_backend_commons.rb`): a broadcast is a row in `solid_cable_messages`, every web process
polls the table and pushes new rows to its subscribers. No Redis, no second database: the table
comes from this gem's `db/migrate/20261205000001_create_solid_cable_tables.rb` (solid_cable
4.1.0's `cable_schema.rb`), added to the host's migration paths by
`config/initializers/add_to_db_migrations.rb` like the other migrations, and `SolidCable::Record`
uses the app's connection because the host's `cable.yml` has no `connects_to`. So the web process
and the job worker (another process) broadcast to the same table and reach the same subscribers.

The host owns `config/cable.yml`; this is its whole content, written by
`bin/rails generate thecore_backend_commons:install` (`lib/generators/thecore_backend_commons/install/`,
always overwrites; the dummy app runs on the same file):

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

- `polling_interval` 0.1 s: one cheap indexed query per web process every 100 ms while it has
  subscribers; latency up to that much. `message_retention` 1 day: older rows are deleted by
  Solid Cable's autotrim (inline, in a background thread of the broadcasting process; no job and
  no schedule needed).
- solid_cable 4.1 writes broadcasts from a per-process writer thread and polls from a listener
  thread, each checking a connection out of the pool for a moment: keep the pool a couple of
  connections above the web server's threads (e.g. `pool` = Puma threads + 2).
- Hosts drop `redis` from their Gemfile once nothing else needs it (thecore_auth_commons#11 moves the
  failed-login limit off Redis); this gem never depended on it. `thecore_background_jobs` keeps
  `redis-client` for its first-boot import of the jobs left in Redis.
- Tests: `test/channels/solid_cable_delivery_test.rb` (real commits, the dummy app's production
  `cable.yml`: adapter and connection, a broadcast from the web process and one from a forked
  worker-like process reach a subscriber, an invalid save arrives as `valid: false`) and
  `test/generators/install_generator_test.rb`.

## Channels

Frontend-facing contract (connecting, channels, message shapes, what changed in 3.13.0):
`docs/frontend/action-cable.md`. Keep it accurate whenever a channel or a message changes.

**`ActivityLogChannel`** (`app/channels/activity_log_channel.rb`) and **record-change messages**
(`ThecoreBackendCommons::ActivityLog`, `lib/thecore_backend_commons/activity_log.rb`, 3.13.0):

- **Off by default.** The ThecoreSettings value `action_cable.broadcast_record_changes` (seeded
  `"false"` by `db/seeds.rb`; `save_setting` writes only a blank value, so an admin's `"true"`
  survives deploys) turns it on; `true`/`1`/`yes`/`on`, case-insensitive. `ActivityLog.enabled?`
  reads it at most once per `CACHE_SECONDS` (60) per process, so a save never pays a query for it.
  Saving an `action_cable` setting forgets the cached value at once in the saving process
  (`ActivityLog::SettingHook`, included into `ThecoreSettings::Setting` from
  `config/initializers/activity_log.rb` in `to_prepare`, once); other processes (web workers,
  job workers) see it within a minute. `ActivityLog.reset!` forgets it by hand. A failed read counts as
  off.
- **Off:** `BaseApplicationRecordConcern`'s `message_ok` (`after_commit`), `message_ko`
  (`after_rollback`) and `validation_ko` (`after_validation`) broadcast nothing, and
  `ActivityLogChannel#subscribed` rejects the subscription.
- **The room is this gem's alone** (since 3.19.0, #24): only `ActivityLog` broadcasts to `"messages"`; thecore_tcp_debug (3.2.0, `TcpDebugChannel`) and thecore-tracker-tracks (3.7.0, `RfidDebugChannel`) have their own admin-only channels and no longer need `broadcast_record_changes`.
- **On:** the channel streams the `"messages"` room (`ActivityLog::ROOM`) to every authenticated
  connection, and each change of a model whose class attribute `broadcast_record_changes` is true
  (the default; `false` for `User`, `Role` and their subclasses, and for any model or ATOM that sets
  `self.broadcast_record_changes = false`: 3.19.0, #22) sends
  `ActivityLog.message`: `{topic: :record, action, class, id, success, valid, errors}`. **Never
  the record or any attribute**: the room has no per-user authorization, so clients read the data
  through the REST API, where CanCan applies. `validation_ko` reports `create` for a new record and
  `update` otherwise (transaction state is not known yet at validation).
- **`valid: false` leaves after the transaction around the save has ended** (#11): `validation_ko`
  captures the outcome and registers it on the open transaction (`current_transaction.after_rollback`
  and `.after_commit`), so it is sent once, after the invalid save's own ROLLBACK, or after the
  caller's outer transaction commits or rolls back. Only a failed `save`/`save!` (so `create`, `update`) announces it: a bare `valid?` or `invalid?` announces nothing (3.19.0, #23).
  Sent from inside the transaction, a Solid Cable broadcast written on the caller's connection
  (solid_cable < 4.1, verified on 4.0.2) is rolled back with the save; 4.1's writer thread uses its
  own connection, but the message no longer depends on that. Test:
  `test/models/record_change_after_rollback_test.rb` (real transactions).
- **A message that cannot be sent never fails the change** (3.13.1, GitHub #6): `ActivityLog.broadcast`
  rescues `StandardError` (adapter missing, database down, …), logs one error line with model, id and
  exception class, and reports it with `Rails.error.report(e, handled: true, context: {model, id})`.
  The change is already committed when `message_ok` runs; before, the exception reached the caller
  (500 on a committed save/destroy, code after it skipped). Tests:
  `test/models/record_change_broadcast_failure_test.rb`.
- `ActivityLogChannel#receive` answers a `{namespace: "subscriptions"}` message to the sender only
  (`transmit`).
- Tests: `test/models/record_change_broadcast_test.rb` (PushSubscriber with the concern, as in
  production: off/on, keys, no attribute values, failed validation, one settings query for many
  saves, immediate effect of a setting change, User excluded) and
  `test/channels/activity_log_channel_test.rb` (rejected when off, streams when on,
  `receive` transmits only).

## Allowed origins (convention over configuration, since 3.20.0, #44, and 3.21.0, #45; first restricted in 3.19.0, #21)

`config/initializers/application_config.rb` sets `config.action_cable.allow_same_origin_as_host = true`
and `allowed_request_origins = ThecoreBackendCommons.action_cable_allowed_origins(ENV["ACTION_CABLE_ALLOWED_ORIGINS"], frontend_url: ENV["FRONTEND_URL"], logger: Rails.logger)`
(`lib/thecore_backend_commons.rb`). A WebSocket handshake is accepted when its `Origin` is:

- the backend's own origin, as Action Cable sees it (`<scheme>://<Host header>`, the scheme from
  `X-Forwarded-Proto` behind a TLS-terminating proxy) **or** as Rails' `request.base_url` gives it
  (`X-Forwarded-Host` too): `CableConnectionConcern#allow_request_origin?` (BC-087). No trust is
  added: Rails already builds URLs from these headers, `config.hosts` (where the host sets it) still
  applies, and a browser cannot set them on a cross-site WebSocket;
- a **sibling** of the backend's host (`ThecoreBackendCommons.sibling_origin?`, called by the same
  `allow_request_origin?`, BC-088, 3.21.0): same scheme as `request.scheme`, and a host under the
  parent domain of `request.host` (the host minus its first label), on a dot boundary, any port.
  Backend `api.labs.example.com` accepts `https://planner.labs.example.com`, never
  `https://labs.example.com`, `https://xlabs.example.com` or `https://planner.labs.example.com.attacker.io`.
  No sibling rule for an IP address, a single-label host or a parent that is a single label (a
  TLD). Rationale: one backend serves several frontends (MyApp: planner and maintainer) on sibling
  subdomains; the WebSocket is authenticated by the user's token, the origin check only defends
  against other sites, and whoever controls a sibling subdomain controls the installation's domain;
- the origins of `FRONTEND_URL` (one URL or a comma-separated list, BC-089; `scheme://host[:port]`,
  lowercased, default port and path dropped); blank or not an absolute `http(s)` URL: ignored, with a
  warning at boot (BC-085);
- a local frontend dev server: `http://localhost:5173`, `:3000`, `:8080` and the `127.0.0.1`
  equivalents (`ThecoreBackendCommons::LOCAL_FRONTEND_DEV_ORIGINS`, BC-086);
- one of the exact origins in `ACTION_CABLE_ALLOWED_ORIGINS`, comma-separated, scheme + host +
  port, no path (spaces and a trailing `/` are dropped; no wildcards): **only extra frontends**
  on another domain, never required; values set for 3.19.0 keep working (BC-074);
- absent (`nil`: native clients, server-to-server) or `file://` (mobile app shells).

Anything else is refused with `Request origin not allowed: <origin>` in the log. Behind an unknown
customer proxy the backend's own origin may not match (the proxy may rewrite `Host` or not forward
`X-Forwarded-*`), which is why `FRONTEND_URL` is the main source: the frontend lives on another host
anyway. Before 3.19.0 any `http(s)://` origin was accepted (`[/http:\/\/*/, /https:\/\/*/, …]`); in
3.19.0 only the own origin unless the variable listed the frontend.

## Connection authentication (`config/initializers/concern_cable_connection.rb`)

`CableConnectionConcern` is `include`d into the host's `ApplicationCable::Connection` (by
`config/initializers/after_initialize.rb`, from `to_prepare`) and identifies `current_user` for every WebSocket
connection. `find_verified_user` tries, in order: an existing Warden/Devise session (cookie-based,
e.g. RailsAdmin), a machine-to-machine token with REST's rules (thecore-example-overrides'
`AuthorizeMachine2Machine`, since 3.19.0, #19/#43): a token containing a dot is never one; else
`users.access_token_digest = SHA256(token)` (one indexed lookup), else the legacy bcrypt
`users.encrypted_access_token` (one comparison per user still holding one; an invalid hash skips
only its user), which moves to the digest once accepted; both columns optional (a host without
thecore-example-overrides has neither). Then a JWT.

**The JWT signature is verified** (since 3.9.1), by the decoder registered in the **JWT decoder
extension point** `ThecoreBackendCommons.jwt_decoder` (`lib/thecore_backend_commons/jwt_decoder.rb`,
Optional integration kind B, thecore ADR 0014; 3.17.0). Contract: a callable taking the token and
returning the verified payload (a Hash with `user_id`), or raising for a refused token;
`ThecoreBackendCommons.decode_jwt` turns any error into `nil`. The default verifies
`JWT.decode(token, Rails.application.secret_key_base, true, algorithm: "HS256", required_claims: ["exp"])`:
the signature, and an `exp` that must be present and in the future (since 3.19.0, #18: before it a
token without `exp` never expired, and the secret was the credentials' `secret_key_base`, else
`ENV["SECRET_KEY_BASE"]`).
`model_driven_api` registers its `JsonWebToken.decode` at boot (model_driven_api#9), so the WebSocket
shares the REST API's key rotation (`SECRET_KEY_BASE_PREVIOUS`) and single-session (`UsedToken`)
checks. Until 3.16 this gem probed `defined?(::JsonWebToken)` instead; the two gems are released and
taken by the hosts as a pair, or a host with model_driven_api falls back to the default and loses
those two checks on the WebSocket. Before
3.9.1 it decoded with verification disabled (`JWT.decode(m, key, false)`), so a token carrying any
`user_id` but signed with an attacker-chosen key authenticated as that user. `test/channels/application_cable/connection_test.rb` (BC-001..BC-007), `m2m_token_test.rb`
(BC-008..BC-011), `jwt_decoder_test.rb` (BC-012..BC-014: the default decoder's accepted and refused
tokens, its secret, a registered decoder) and `locked_user_test.rb` (BC-015) cover it. The dummy
`users` table has neither m2m column (they come from thecore-example-overrides, above this gem), so the
default run covers a host without m2m tokens; the m2m tests add the columns inside their own
transaction.

**Locked users are refused** (3.12.0, private ticket 6051): whichever credential matched (session, m2m token,
JWT), the user must pass `User#active_for_authentication?` (thecore_auth_commons >= 3.7.0, a gemspec
floor: `super && !locked?`), else the connection is rejected. On a real host Devise's
`after_set_user` hook already refuses a locked session user by `throw :warden` while
`env["warden"].user` fetches it; the WebSocket handler runs outside the Warden middleware's `catch`,
so `find_verified_user` catches it itself and falls through to the tokens (until 3.12.0 that throw
escaped as `UncaughtThrowError`). The dummy `User` mirrors the predicate (`!locked?`) and its
schema has `locked`; the connection test covers a locked user by JWT, by Warden session, by a
Devise-style throw and by m2m token. Since 3.19.0 (#20) locking a user also closes the WebSockets they have open: `ThecoreBackendCommonsUserConcern` sends `ActionCable.server.remote_connections.where(current_user: user).disconnect` after the commit that sets `locked` to `true` (through the cable adapter, so every process closes its own; the client's reconnect is refused). Before it, a WebSocket opened before the lock stayed open until it dropped.
