# ActionCable

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (ActivityLogChannel, WebSocket connection authentication). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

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
- **On:** the channel streams the `"messages"` room (`ActivityLog::ROOM`) to every authenticated
  connection, and each change of a model other than `User`/`Role` sends
  `ActivityLog.message`: `{topic: :record, action, class, id, success, valid, errors}`. **Never
  the record or any attribute**: the room has no per-user authorization, so clients read the data
  through the REST API, where CanCan applies. `validation_ko` reports `create` for a new record and
  `update` otherwise (transaction state is not known yet at validation).
- **A message that cannot be sent never fails the change** (3.13.1, GitHub #6): `ActivityLog.broadcast`
  rescues `StandardError` (adapter missing, Redis down, …), logs one error line with model, id and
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

## Connection authentication (`config/initializers/concern_cable_connection.rb`)

`CableConnectionConcern` is `include`d into the host's `ApplicationCable::Connection` (by
`config/initializers/after_initialize.rb`) and identifies `current_user` for every WebSocket
connection. `find_verified_user` tries, in order: an existing Warden/Devise session (cookie-based,
e.g. RailsAdmin), a machine-to-machine token (bcrypt-compared against each user's
`encrypted_access_token`), then a JWT.

**The JWT signature is verified** (since 3.9.1). `decode_verified_jwt` reuses `model_driven_api`'s
`JsonWebToken.decode` when that constant is defined — so the WebSocket shares the REST API's signing
key, key-rotation (`SECRET_KEY_BASE_PREVIOUS`) and single-session (`UsedToken`) handling — and falls
back to a signature-verifying `JWT.decode(token, secret, true, algorithm: "HS256")` when it isn't
(this gem's dummy app has no `model_driven_api`, so the fallback is what the tests exercise). Before
3.9.1 it decoded with verification disabled (`JWT.decode(m, key, false)`), so a token carrying any
`user_id` but signed with an attacker-chosen key authenticated as that user. `test/channels/application_cable/connection_test.rb` covers a valid token,
a forged-signature token, an `alg=none` token, a missing token, and a validly-signed token for an
unknown user. The dummy `users` table has no `encrypted_access_token` (that column comes from
thecore-example-overrides, above this gem), so the default run covers a host without m2m tokens; the
m2m test adds the column inside its own transaction.

**Locked users are refused** (3.12.0, private ticket 6051): whichever credential matched (session, m2m token,
JWT), the user must pass `User#active_for_authentication?` (thecore_auth_commons >= 3.7.0, a gemspec
floor: `super && !locked?`), else the connection is rejected. On a real host Devise's
`after_set_user` hook already refuses a locked session user by `throw :warden` while
`env["warden"].user` fetches it; the WebSocket handler runs outside the Warden middleware's `catch`,
so `find_verified_user` catches it itself and falls through to the tokens (until 3.12.0 that throw
escaped as `UncaughtThrowError`). The dummy `User` mirrors the predicate (`!locked?`) and its
schema has `locked`; the connection test covers a locked user by JWT, by Warden session, by a
Devise-style throw and by m2m token. Only new connections are checked: a WebSocket opened before the lock stays open until it drops (the next reconnect is refused; ActionCable re-authenticates only on connect).
