# Behaviour inventory: thecore_backend_commons

- **ATOM**: thecore_backend_commons, release line 3 (3.21.1)
- **Last full audit**: 2026-12-13 (3.18.0; Phase B fixes and coverage landed in 3.19.0)
- **Seams**: [WebSocket connection authentication](#websocket-connection-authentication) · [Record-change messages](#record-change-messages) · [Web Push](#web-push) · [Solid Cable adapter and install generator](#solid-cable-adapter-and-install-generator) · [SMTP settings and tester](#smtp-settings-and-tester) · [Time zone aware attributes](#time-zone-aware-attributes) · [Default modules and base record concern](#default-modules-and-base-record-concern) · [Framework-imposed host config](#framework-imposed-host-config)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `BC-`).
Inventory, tests and code change in the same commit.

Every shipped file belongs to one seam: `lib/thecore_backend_commons/version.rb` and the
`require` lines of `lib/thecore_backend_commons.rb` are internal to the seam that uses each library
(the libraries no shipped code uses are in [Framework-imposed host config](#framework-imposed-host-config)),
and `db/seeds.rb` is split by namespace (`main` → Framework-imposed host config, `smtp` → SMTP,
`vapid` → Web Push, `action_cable` → Record-change messages).

Values below come from probes in the Dummy app on PostgreSQL on 2026-12-13 (a scratch test, deleted
afterwards), with the bundle CI resolves (rails 8.1.4.1, thecore_auth_commons 3.17.0,
thecore_settings 3.7.2, jwt 3.4.0, web-push 3.1.0, solid_cable 4.1.0), unless an entry
says "read only".

## WebSocket connection authentication

Who may open a WebSocket and as which user. `CableConnectionConcern`
(`config/initializers/concern_cable_connection.rb`), included into the host's
`ApplicationCable::Connection` by `config/initializers/after_initialize.rb`; it identifies
`current_user` from, in order, the Warden session, a machine-to-machine (m2m) token, a JWT. The JWT
goes through the extension point `ThecoreBackendCommons.jwt_decoder` / `ThecoreBackendCommons.decode_jwt`
(`lib/thecore_backend_commons/jwt_decoder.rb`, default `JwtDecoder::DEFAULT`). The allowed origins
of the handshake are set in [Framework-imposed host config](#framework-imposed-host-config) (BC-074).

Callers outside this gem: model_driven_api registers `JsonWebToken.decode` as the decoder
(`lib/model_driven_api/engine.rb:34`, initializer `register_jwt_decoder`; in every release/3 host,
all ten of which bundle model_driven_api, so the default decoder runs only in the Dummy app);
every host's empty `app/channels/application_cable/connection.rb` (the ten clones in `vendor/hosts`
and MyApp ACME), written by thecore_generators' `lib/templates/app_template.rb:220`; the channels
that rely on `current_user` (this gem's two, thecore_ui_rails_admin's `GeneralComputationChannel`);
the m2m columns `users.access_token_digest` (SHA-256, unique index) and the legacy
`users.encrypted_access_token` (bcrypt) from thecore-example-overrides, whose `AuthorizeMachine2Machine`
applies the same rules on REST (present in the hosts' `db/schema.rb`); the frontends, which connect to `/cable?token=<jwt>` per `docs/frontend/action-cable.md`;
thecore-tracker-tracks' EventMachine client (`app/models/concerns/endpoints/track.rb:115`, `?token=`).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-001 | host contract | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-002 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-003 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-004 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-005 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-006 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-007 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-008 | security | confirmed | `test/channels/application_cable/m2m_token_test.rb` |
| BC-009 | security | confirmed | `test/channels/application_cable/m2m_token_test.rb` |
| BC-010 | host contract | confirmed | `test/channels/application_cable/m2m_token_test.rb` |
| BC-011 | security | confirmed | `test/channels/application_cable/m2m_token_test.rb` |
| BC-012 | security | confirmed | `test/channels/application_cable/jwt_decoder_test.rb` |
| BC-013 | security | confirmed | `test/channels/application_cable/jwt_decoder_test.rb` |
| BC-014 | host contract | confirmed | `test/channels/application_cable/jwt_decoder_test.rb` |
| BC-015 | security | confirmed | `test/channels/application_cable/locked_user_test.rb` |
| BC-090 | security | confirmed | `test/channels/connection_reload_test.rb` |


**BC-001 The host's connection gets this authentication.** Given a host that defines
`ApplicationCable::Connection < ActionCable::Connection::Base` (empty, as every release/3 host's is),
when the app finishes initializing, then `CableConnectionConcern` is included into it: the
connection is `identified_by :current_user` and `connect` sets `current_user` to the verified user
or rejects the connection. A host without `ApplicationCable::Connection` fails at boot with
`NameError` (read only).

**BC-002 A Warden session comes first.** Given a request whose `env["warden"].user` is an unlocked
`User`, when it connects (with or without a token), then `current_user` is that user and no token is
looked at.

**BC-003 A locked session user is refused.** Given `env["warden"].user` is a `User` with
`locked: true`, when it connects, even with a valid JWT of an unlocked user in `?token=`, then the
connection is rejected.

**BC-004 Devise's refusal falls through to the tokens.** Given a Warden whose `user` throws
`:warden` (Devise refusing the session's user), when it connects, then the throw is caught and the
tokens decide: with no token the connection is rejected (before 3.12.0 the throw escaped as
`UncaughtThrowError`).

**BC-005 A session object that is not a `User` is ignored.** Given `env["warden"].user` returns an
object that is not a `User` (another Devise scope's model), when it connects with a valid JWT,
then it connects as the JWT's user.

**BC-006 Where the token is read.** Given a valid JWT `T`, when it connects: `?token=T` → connected;
no query and `Authorization: Bearer T` → connected; `Authorization: Token T` → connected (any first
word); `Authorization: Bearer T extra` → connected (the second word is read); `Authorization: T`
(no scheme) → rejected; `?token=` blank and `Authorization: Bearer T` → connected; `?token=bad` and
`Authorization: Bearer T` → rejected (the query wins).

**BC-007 No token, no connection.** Given no session user, when it connects with neither a `token`
query parameter nor an `Authorization` header, then the connection is rejected.

**BC-008 An m2m token connects as its user, as on REST.** Given the `users` table has
`access_token_digest` and a user whose digest is `Digest::SHA256.hexdigest("m2m-secret")` (how
thecore-example-overrides' `generate_token!` stores a token), when it connects with
`?token=m2m-secret`, then `current_user` is that user, found with one indexed lookup. Given only the
legacy `encrypted_access_token` holding `BCrypt::Password.create("m2m-secret")`, the same token
connects as that user; with both columns, an accepted legacy token moves to the digest
(`access_token_digest` set, `encrypted_access_token` cleared), as thecore-example-overrides'
`AuthorizeMachine2Machine` does on REST, and keeps connecting. Once the user is locked, the token is
rejected (a refused legacy token is not moved). Fixed in 3.19.0 (#43): before it, only
`encrypted_access_token` was read, so a token moved to the digest by its first REST use was refused
on the WebSocket.

**BC-009 A corrupt legacy digest skips only that user.** Given two users with
`encrypted_access_token`, the first scanned holding `"not-a-bcrypt"` and the second
`BCrypt::Password.create("m2m-secret")`, when it connects with `?token=m2m-secret`, then it
connects as the second user. Fixed in 3.19.0 (#19): before it, the corrupt digest ended the scan
and the connection was rejected until that digest was made a valid bcrypt.

**BC-010 No m2m column, no m2m step.** Given a `users` table with neither `access_token_digest` nor
`encrypted_access_token` (the Dummy app's, any host without thecore-example-overrides), when it
connects with any token, then only the JWT step runs, and the transaction is not aborted by a
missing column. Each column is used only where it exists (host contract, kind C).

**BC-011 A token containing a dot is never an m2m token.** Given the `users` table has the m2m
columns, when it connects with a token containing a dot (a JWT; `"aaa.bbb.ccc"` or `"aaa.bbb"`,
even when a user's digest or bcrypt hash is of that string), then no m2m lookup runs and the token
goes straight to the JWT decoder: a valid JWT connects, those two are rejected; any other token is
looked up as an m2m token first (BC-008). This is REST's rule (thecore-example-overrides: a machine
token, URL-safe base64, never has a dot). Fixed in 3.19.0 (#19): before it, every token, JWTs
included, was first bcrypt-compared with every user's digest.

**BC-012 The default JWT check.** Given no decoder registered (the default, HS256 with the secret
of BC-013) and a user with id `U`, when it connects with `?token=` and: a token signed HS256 with
the secret carrying `user_id: U` and an `exp` in the future → connected; `user_id: "U"` (a string)
→ connected; no `exp` → rejected; `exp` in the past → rejected; `nbf` one hour ahead → rejected;
signed with another secret → rejected; `alg: none` → rejected; HS512 with the same secret →
rejected; no `user_id` (e.g. `sub: U`) → rejected; `user_id` of no user → rejected. Fixed in 3.19.0
(#18): before it, a token without `exp` connected (it never expired).

**BC-013 The default decoder's secret.** Given no decoder registered, then the default decoder
verifies with `Rails.application.secret_key_base`, read at every connection: `ENV["SECRET_KEY_BASE"]`,
else the credentials' `secret_key_base`, else (development and test) the generated
`tmp/local_secret.txt`; a token signed with any other secret is rejected. Fixed in 3.19.0 (#18):
before it, the decoder used the credentials' `secret_key_base`, else `ENV["SECRET_KEY_BASE"]`, and
with both unset every JWT connection was rejected.

**BC-014 A registered decoder decides.** Given
`ThecoreBackendCommons.jwt_decoder = ->(token) { … }` (process-wide; model_driven_api sets
`JsonWebToken.decode`), when it connects with `?token=x`, then: the decoder returns
`{ "user_id" => U }` or `{ user_id: U }` → connected as `U` (indifferent access); it raises (e.g.
`"Token is invalidated by new login"`) → rejected, even for a token the default would accept; it
returns `nil` or an Array → rejected. `decode_jwt` never raises: any `StandardError` from the
decoder becomes `nil`.

**BC-090 The authentication survives a code reload.** Given development with reloading, when
`Rails.application.reloader.reload!` rebuilds the host's `ApplicationCable::Connection`, then it includes
`CableConnectionConcern` and is `identified_by :current_user` again (`to_prepare`). Fixed in 3.21.1
([#46](https://github.com/gabrieletassoni/thecore_backend_commons/issues/46)): before it, WebSockets had
no `current_user` until the server restarted.

**BC-015 A locked user is refused and disconnected.** Given a user found by JWT or m2m token with
`active_for_authentication?` false (thecore_auth_commons' `User`: `locked: true`), when it
connects, then the connection is rejected. When a `User` becomes locked (`locked` saved as `true`,
after the commit), then `ActionCable.server.remote_connections.where(current_user: user).disconnect`
sends `{ type: "disconnect", reconnect: true }` on `"action_cable/<user's GlobalID>"`, closing every
connection they have open in any process (the client's reconnect is then refused); a save that does
not lock them sends nothing, and a failure to send is logged and reported, never failing the lock.
Fixed in 3.19.0 (#20): before it, a connection opened before the lock stayed open until it dropped.

## Record-change messages

Announcements on the shared `"messages"` room that a record changed: `ThecoreBackendCommons::ActivityLog`
(`lib/thecore_backend_commons/activity_log.rb`: `enabled?`, `reset!`, `message`, `broadcast`,
`SettingHook`, included into `ThecoreSettings::Setting` by `config/initializers/activity_log.rb`),
the callbacks `validation_ko` / `message_ok` / `message_ko` / `broadcast_record_change` of
`BaseApplicationRecordConcern` (`config/initializers/concern_application_record.rb`), the channel
`ActivityLogChannel` (`app/channels/activity_log_channel.rb`; `unsubscribed` is empty) and the seed
`action_cable.broadcast_record_changes = "false"` (`db/seeds.rb:29`). Which models carry the
callbacks is in [Default modules and base record concern](#default-modules-and-base-record-concern).

Callers outside this gem: MyApp ACME' `test/integration/record_change_broadcast_test.rb`;
myfleet-default's migration `20261203120000_enable_activity_log_broadcast.rb` (turned the setting on
for the on-demand inventory; no longer needed by the consoles since thecore-tracker-tracks 3.7.0);
until thecore_tcp_debug 3.2.0 and thecore-tracker-tracks 3.7.0, those two ATOMs' consoles (BC-027);
the frontends per `docs/frontend/action-cable.md`.

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-016 | security | confirmed | `test/models/record_change_broadcast_test.rb`, `test/channels/activity_log_channel_test.rb`, `test/db/seeds_test.rb` |
| BC-017 | security | confirmed | `test/lib/thecore_backend_commons/activity_log_test.rb`, `test/models/record_change_broadcast_test.rb` |
| BC-018 | other | confirmed | `test/models/record_change_broadcast_test.rb` |
| BC-019 | security | confirmed | `test/models/record_change_broadcast_test.rb` |
| BC-020 | data integrity | confirmed | `test/models/record_change_broadcast_test.rb` |
| BC-021 | data integrity | confirmed | `test/models/record_change_after_rollback_test.rb`, `test/models/record_change_broadcast_test.rb`, `test/channels/solid_cable_delivery_test.rb` |
| BC-022 | data integrity | confirmed | `test/models/record_change_after_rollback_test.rb` |
| BC-023 | data integrity | confirmed | `test/models/record_change_broadcast_failure_test.rb` |
| BC-024 | security | confirmed | `test/models/record_change_switch_test.rb` |
| BC-025 | security | confirmed | `test/channels/activity_log_channel_test.rb` |
| BC-026 | other | confirmed | `test/channels/activity_log_channel_test.rb` |
| BC-027 | host contract | confirmed | `test/channels/activity_log_channel_test.rb` |


**BC-016 Off by default.** Given no `action_cable.broadcast_record_changes` row, or the seeded
`"false"`, when a model with `BaseApplicationRecordConcern` is created, updated, destroyed or fails
validation, then nothing is broadcast; and a subscription to `ActivityLogChannel` is rejected. The
seed writes `"false"` only where the value is blank, so an admin's `"true"` survives deploys.

**BC-017 Which values turn it on.** Given `broadcast_record_changes` holds `"true"`, `"TRUE"`,
`" yes "`, `"on"` or `"1"`, then `ActivityLog.enabled?` is `true`; `"t"`, `"y"`, `"enabled"`, `""`,
`"false"` or no row give `false`. A database error while reading it (any `ActiveRecord::ActiveRecordError`)
gives `false`.

**BC-018 The setting is cached per process.** Given `enabled?` was read, when it is asked again within
60 seconds (`CACHE_SECONDS`), then no query runs; saving any `ThecoreSettings::Setting` with
`ns: "action_cable"` forgets the cached value in the saving process at once (other processes see it
within 60 s); `ActivityLog.reset!` forgets it by hand.

**BC-019 The message never carries the record.** Given broadcasting is on, when a record changes,
then the room `"messages"` receives exactly
`{ topic: :record, action:, class: "<Model>", id:, success:, valid:, errors: }` and no attribute
value.

**BC-020 Which writes are announced.** Given broadcasting is on, then after the commit: `create!` →
`action: :create, success: true, valid: true, errors: []`; `update!` and `touch` → `:update`;
`destroy` → `:destroy`. `update_columns`, `insert_all`, `delete` and `delete_all` announce nothing
(no callbacks), e.g. model_driven_api's `PushMessage.insert_all` in `broadcast_push`.

**BC-021 A failed save is announced after its transaction.** Given broadcasting is on, when a
`save`, `save!`, `create` or `update` fails validation, then one message
`success: false, valid: false, errors: ["Endpoint can't be blank"]` (full messages, de-duplicated)
leaves after the save's rollback, with `action: :create` for a new record and `:update` otherwise;
inside an outer transaction it leaves when that one commits or rolls back. A bare `valid?` or
`invalid?` announces nothing. With Solid Cable it reaches the client as `valid: false`. Fixed in
3.19.0 (#23): before it, a plain `valid?` outside a save announced at once, once per call (two
`valid?` → two messages).

**BC-022 A save rolled back for another reason.** Given broadcasting is on, when a valid save is
rolled back (an exception or `ActiveRecord::Rollback` in the transaction), then the message is
`success: false, valid: true, errors: []` with the action detected from the transaction.

**BC-023 A message that cannot be sent never fails the change.** Given broadcasting is on and
`ActionCable.server.broadcast` raises, when a record is saved, updated, destroyed, fails validation
or is rolled back, then the change behaves as without broadcasting (committed, or `false` with its
errors), one error line
`[ActivityLog] record-change message not sent for <Model>#<id>: <Class>: <message>` is logged and
`Rails.error.report(e, handled: true, context: { model:, id: })` is called once per message.

**BC-024 A class-level switch, off for users and roles.** Given broadcasting is on, then every
model with `BaseApplicationRecordConcern` has the class attribute `broadcast_record_changes`
(default `true`) and is announced; a model or ATOM that sets `self.broadcast_record_changes = false`
is not announced, nor are its subclasses; `User` and `Role` have it `false`, so a user, a role or a
record of a `User` subclass (`AdminUserProbe < User`) is never announced. Fixed in 3.19.0 (#22):
before it, only classes named exactly `"User"` or `"Role"` were skipped, so a `User` subclass was
announced and no other model could opt out.

**BC-025 Who may subscribe.** Given broadcasting is on, when any connection (any authenticated user;
the channel itself does not look at `current_user`) subscribes to `ActivityLogChannel`, then it
streams `"messages"` and receives every record-change message and every other message broadcast to
that room. When off, the subscription is rejected.

**BC-026 The ping answers the sender only.** Given a subscription, when the client sends
`{ "namespace": "subscriptions", "message": "ping", "topic": "t" }`, then only that client receives
`{ "message": "ActionCable is connected and received: ping", "topic": "t" }` (`"general"` when
`topic` is blank); any other `namespace` gets no answer.

**BC-027 No other ATOM shares the room.** Given this gem, then `ActivityLogChannel` streams only
`"messages"`, and only `ActivityLog` broadcasts there: the room carries record-change messages
(BC-019) and nothing else (the ping of BC-026 answers the sender only). The consoles that used to
share it have their own admin-only channels, which work whatever `broadcast_record_changes` holds:
thecore_tcp_debug 3.2.0 `TcpDebugChannel` ([thecore_tcp_debug#3](https://github.com/gabrieletassoni/thecore_tcp_debug/issues/3))
and thecore-tracker-tracks 3.7.0 `RfidDebugChannel` ([private ticket 7148]((private ticket))).
Fixed in 3.19.0 (#24): before it, those two ATOMs broadcast `{ topic: :tcp_debug | :rfid_debug |
:rfid_raw_tag_reading, … }` to `"messages"`, so their pages worked only where record-change
messages were on, and then every authenticated user received TCP debug output and raw RFID reads
(myfleet-default turned the setting on by migration for this reason).

## Web Push

Browser push notifications with VAPID. Models `PushSubscriber` (`app/models/push_subscriber.rb`:
`subscribe_for`, `active`, `expire!`) and `PushMessage` (`app/models/push_message.rb`); the user side
`ThecoreBackendCommonsUserConcern` (`config/initializers/concern_user.rb`, its commented-out
`to_prepare` block is dead text); `ThecoreBackendCommons::PushNotificationService`
(`lib/thecore_backend_commons/push_notification_service.rb`); `PushDispatchJob`
(`app/jobs/push_dispatch_job.rb`); `PushNotificationChannel` (`app/channels/push_notification_channel.rb`);
the `vapid` seeds (`db/seeds.rb:15-24`); the migrations `20260616000001`, `20260616000002`,
`20260625000001`, `20260629000001`, `20260908000010`, `20261213000001` (the foreign key of BC-031). The time zone columns of `PushMessage` are
in [Time zone aware attributes](#time-zone-aware-attributes).

Callers outside this gem: model_driven_api's `Endpoints::PushSubscriber`
(`app/models/endpoints/push_subscriber.rb`: `vapid_public_key` reads `vapid.public_key`,
`subscribe` calls `subscribe_for`, `send_push` single calls `PushNotificationService.dispatch`,
`send_push` bulk and `broadcast_push` write `PushMessage.insert_all` and enqueue
`PushDispatchJob.perform_later(id)`, `acknowledge` sets `received_at`/`read_at`), its
`ModelDrivenApiPushSubscriber`/`ModelDrivenApiPushMessage` json_attrs and `raw_sql_grants.rb`;
thecore_ui_rails_admin's root action `push_notification_test` (`lib/root_actions/push_notification_test.rb`,
creates messages and calls `dispatch`) and its RailsAdmin concerns for both models; MyApp ACME'
`config/initializers/push_subscriber_concern.rb` (the `server_time_zone` custom action on
`Endpoints::PushSubscriber`); the frontends, per `docs/frontend/action-cable.md`. Nothing outside
this gem's tests calls `PushNotificationChannel.broadcast_to`.

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-028 | data integrity | confirmed | `test/models/push_subscriber_test.rb` |
| BC-029 | data integrity | confirmed | `test/models/push_subscriber_test.rb` |
| BC-030 | data integrity | confirmed | `test/models/push_message_test.rb` |
| BC-031 | data integrity | confirmed | `test/db/push_tables_test.rb` |
| BC-032 | host contract | confirmed | `test/models/push_message_test.rb` |
| BC-033 | external integrations | confirmed | `test/services/push_notification_service_test.rb`, `test/services/push_vapid_test.rb` |
| BC-034 | external integrations | confirmed | `test/services/push_notification_service_test.rb` |
| BC-035 | external integrations | confirmed | `test/services/push_notification_service_test.rb`, `test/jobs/push_dispatch_job_test.rb` |
| BC-036 | data integrity | confirmed | `test/services/push_pruning_test.rb` |
| BC-037 | external integrations | confirmed | `test/services/push_notification_service_test.rb` |
| BC-038 | host contract | confirmed | `test/jobs/push_dispatch_job_test.rb` |
| BC-039 | security | confirmed | `test/channels/push_notification_channel_test.rb` |
| BC-040 | host contract | confirmed | `test/services/push_stream_test.rb` |
| BC-041 | external integrations | confirmed | `test/db/seeds_test.rb` |
| BC-042 | data integrity | confirmed | `test/services/push_vapid_test.rb` |


**BC-028 Subscribing a browser.** Given a user, when
`PushSubscriber.subscribe_for(user, endpoint: "https://e/1", p256dh: "k", auth: "a", user_agent: "ua")`,
then a row with those values and `expired_at: nil` is returned. Called again with the same endpoint
(by the same or another user), the same row is updated: `user` becomes the caller, `p256dh`, `auth`
and `user_agent` take the new values (`nil` when omitted) and `expired_at` is cleared. A blank
endpoint raises `ActiveRecord::RecordInvalid` "Endpoint can't be blank"; a nil user "User must
exist"; endpoints are unique (index and validation).

**BC-029 Active and expired subscribers.** Given subscribers, then `PushSubscriber.active` returns
those with `expired_at: nil`; `subscriber.expire!` sets `expired_at` to now.

**BC-030 A push message.** Given a subscriber, then a `PushMessage` needs `title`, `body` and
`push_subscriber`; `sender` (`sender_user_id`) is optional and is not checked against `users`
(`999999999` is valid); `message_type` defaults to `"communication"` and accepts any string.
Destroying the subscriber destroys its messages; destroying a user destroys their subscribers (and
so their messages) and sets `sender_user_id` to `NULL` on the messages they sent
(`dependent: :nullify`), which stay in the recipients' lists. Fixed in 3.19.0 (#28): before it,
destroying a user also destroyed every message they had sent, from other users' lists too.

**BC-031 The push tables.** Given the engine's migrations, then `push_subscribers` has `user_id`
(not null), `endpoint` (text, not null, unique index), `p256dh`, `auth`, `user_agent`, `expired_at`;
`push_messages` has `push_subscriber_id` (not null, foreign key to `push_subscribers`
`ON DELETE CASCADE`), `title` (not null), `body` (not null), `url`, `icon`, `sent_at`,
`received_at`, `read_at`, `sender_user_id` (indexed), `message_type` (not null, default
`"communication"`) and `sent_at_time_zone`, `received_at_time_zone`, `read_at_time_zone`; `user_id`
and `sender_user_id` have no foreign key. Deleting a subscriber row, even without callbacks, deletes
its messages. The migration `20261213000001` deletes orphan `push_messages` (no subscriber) before
adding the constraint. Fixed in 3.19.0 (#28): before it, there was no foreign key, and a subscriber
deleted without callbacks left orphan messages.

**BC-032 Users get their push associations.** Given the host's model named exactly `User`, then it
has `push_subscribers` (`dependent: :destroy`) and `sent_push_messages` (`class_name: "PushMessage"`,
`foreign_key: :sender_user_id`, `dependent: :nullify`); no other model gets them. Fixed in 3.19.0
(#28): before it, `sent_push_messages` was `dependent: :destroy`.

**BC-033 Sending a push.** Given a subscriber that is not expired and a message, when
`PushNotificationService.dispatch(subscriber, message)`, then `WebPush.payload_send` is called with
`endpoint`, `p256dh`, `auth` of the subscriber, `message:` the JSON of
`{ id, title, body, sent_at: <created_at ISO 8601>, type: <message_type>, url, icon }` without nil
keys, and `vapid: { public_key:, private_key:, subject: "mailto:<contact>" }` where the contact is
`vapid.contact_email`, else `smtp.from`, else `admin@example.com` (keys `nil` when unset); on
success `sent_at` is set to now and the message is returned. The settings are read on every
dispatch. Fixed in 3.19.0 (#27): before it, a blank `vapid.contact_email` went straight to
`admin@example.com`.

**BC-034 An expired subscription is retired.** Given the push service answers with
`WebPush::ExpiredSubscription` or `WebPush::InvalidSubscription`, when `dispatch`, then the
subscriber gets `expired_at`, the message keeps `sent_at: nil`, and pruning still runs.

**BC-035 Any other failure is logged, and fails the job.** Given `WebPush.payload_send` raises
anything else (`WebPush::ResponseError` 500, `WebPush::Unauthorized` 403, a refused connection,
missing VAPID keys), when `dispatch`, then
`Rails.logger.error("[PushNotificationService] dispatch failed: <message>")`, the message is
returned with `sent_at: nil`, the subscriber is not expired, pruning is skipped and nothing is
raised. When `PushDispatchJob.perform_now(id)` leaves the message unsent and the subscriber not
expired, then the job raises `PushDispatchJob::NotDelivered` ("PushMessage#<id> not delivered to
PushSubscriber#<id> (see the log)"), so thecore_background_jobs' failure policy records it (jobs
monitor, `THECORE_JOB_RETRIES`); a sent message or an expired subscriber does not raise. Fixed in
3.19.0 (#29): before it, the job ended successfully whatever happened, and a failed push left no
trace outside the log.

**BC-036 Old messages are pruned.** Given `vapid.max_messages_per_subscriber` and a subscriber with
more messages than the limit, when `dispatch` finishes (sent or expired), then the oldest by
`created_at` are deleted (`delete_all`, no callbacks) down to the limit, the dispatched one included
when it is among the oldest: `"2"` with four messages leaves the two newest; no row, `""`, `"abc"`,
`"0"` or a negative number → the default 500. Fixed in 3.19.0 (#27): before it, `""` or `"abc"`
meant limit 0 and deleted every message of the subscriber.

**BC-037 Expired subscribers are skipped.** Given an expired subscriber, when `dispatch` or
`PushDispatchJob.perform_now(id)` runs for one of its messages, then no Web Push is attempted, the
message is returned with `sent_at: nil` and the job does not raise. Fixed in 3.19.0 (#29): before
it, the Web Push was still attempted.

**BC-038 The dispatch job.** Given a `PushMessage` id, when `PushDispatchJob.perform_now(id)`, then
`PushNotificationService.dispatch(message.push_subscriber, message)` is called; for an id with no
message nothing happens. The job is queued on `ThecoreBackgroundJobs.queue_name(:default)`
(`"notset_default"` without `COMPOSE_PROJECT_NAME`).

**BC-039 Who may listen to a subscriber.** Given a connected user, when they subscribe to
`PushNotificationChannel` with: `subscriber_id` of their own active subscriber → streams
`"push_notifications_subscriber_<id>"`; `subscriber_id` of another user's, an expired or a missing
subscriber → confirmed, no stream; `user_id` equal to theirs, compared as strings
(`params[:user_id].to_s == current_user.id.to_s`) → one stream per active subscriber they have at
that moment; another `user_id`, `"<id>abc"` or `" <id>"` → confirmed, no stream; both parameters →
`subscriber_id` decides; neither → confirmed, no stream. Fixed in 3.19.0 (#30): before it,
`user_id` was compared with `to_i`, so `"<id>abc"` matched.

**BC-040 Every push is also delivered on the subscriber's stream.** Given a subscriber that is not
expired and a message, when `PushNotificationService.dispatch(subscriber, message)` has attempted
the Web Push (sent, failed or answered with an expired subscription), then
`PushNotificationChannel.broadcast_message(subscriber, payload)` sends
`"push_notifications_subscriber_<subscriber.id>"` the Web Push payload of BC-033
(`{ id, title, body, sent_at, type, url, icon }`, nil keys dropped); an already expired subscriber
(BC-037) gets nothing; a failure to send on the stream is logged and never raised.
`PushNotificationChannel.broadcast_to` is Action Cable's own. Fixed in 3.19.0 (#25): before it,
`dispatch` sent nothing on the stream, and `PushNotificationChannel.broadcast_to(subscriber, message)`
was overridden to send `message.as_json` (every column) to that stream, called by nobody.

**BC-041 VAPID keys are seeded as one pair.** Given `db/seeds.rb`, when it runs on an installation
without a non-blank `vapid.public_key`, then a new pair is generated with `WebPush.generate_key`
and both keys are written directly, overwriting whatever was there (`public_key` 88 characters,
`private_key` 44, the public key derived from the private one), printing
`"  Generated new VAPID key pair: every browser must subscribe again (existing push subscriptions stop working)"`;
`contact_email` (`""`) and `max_messages_per_subscriber` (`"500"`) are written only when their row
is absent. Run again, nothing changes. Fixed in 3.19.0 (#26): before it, the keys went through
`save_setting`, so with a blank `public_key` and an existing `private_key` the new public key was
written next to the old private key (a pair that never worked), with no word about re-subscribing.

**BC-042 Regenerating the keys orphans the browsers.** Given subscribers registered with the old
public key, when the VAPID pair changes, then every push to them fails (read only: the browsers must
re-subscribe; `CLAUDE.md` rule).

## Solid Cable adapter and install generator

Action Cable's production adapter: Solid Cable on the app's own database. `require "solid_cable"`
in `lib/thecore_backend_commons.rb`, the migration `db/migrate/20261205000001_create_solid_cable_tables.rb`
(run from the engine's path, BC-078), and the generator `thecore_backend_commons:install`
(`lib/generators/thecore_backend_commons/install/install_generator.rb`, template `templates/cable.yml`).

Callers outside this gem: every host's `config/cable.yml` (the ten clones and MyApp ACME, all with
this exact content and its "Written by …" header); thecore_generators' `lib/templates/app_template.rb`
(writes the same file at `:198`, compared byte for byte with this template by its tests, and runs
`generate "thecore_backend_commons:install"` at `:479`); every broadcaster of the ecosystem (this
gem's channels, model_driven_api, thecore_tcp_debug, thecore-tracker-tracks, thecore_ui_rails_admin).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-043 | host contract | confirmed | `test/generators/install_generator_test.rb` |
| BC-044 | host contract | confirmed | `test/channels/solid_cable_delivery_test.rb` |
| BC-045 | data integrity | confirmed | `test/channels/solid_cable_delivery_test.rb` |


**BC-043 The install generator writes cable.yml.** Given a host, with or without a `config/cable.yml`
(a Redis one included), when `bin/rails generate thecore_backend_commons:install`, then
`config/cable.yml` is exactly the template: `development: adapter: async`, `test: adapter: test`,
`production: adapter: solid_cable, polling_interval: 0.1.seconds, message_retention: 1.day`, with
no `connects_to`.

**BC-044 Broadcasts go through the app's database.** Given that production config and the
migration's `solid_cable_messages` table (`channel` binary ≤1024, `payload` binary, `created_at`,
`channel_hash` bigint, indexes on `channel_hash` and `created_at`) in the app's own database, when
the web process or another process (the job worker) broadcasts, then the subscriber of that stream
receives it; an invalid save reaches the client as `valid: false` (BC-021).

**BC-045 Messages are kept one day.** Given the production config, then Solid Cable's autotrim is
on and its trim (run by the broadcasting process after its writes, no job queue, no schedule)
deletes the messages older than one day (`created_at` 25 hours ago) and keeps newer ones (23
hours); subscribers see a message within about 0.1 s.

## SMTP settings and tester

Mail delivery configured from ThecoreSettings `smtp` at send time.
`ThecoreBackendCommons::SmtpConfig` (`lib/thecore_backend_commons/smtp_config.rb`: `setting`,
`delivery_options`), the mailer concern `SmtpDeliverable` (`app/mailers/concerns/smtp_deliverable.rb`:
`configure_smtp_delivery`, `smtp_setting`), `ThecoreBackendCommons::SmtpTester`
(`lib/thecore_backend_commons/smtp_tester.rb`), the rake task `thecore_backend_commons:smtp:test`
(`lib/tasks/thecore_backend_commons_tasks.rake`) and the `smtp` seeds (`db/seeds.rb:4-13`). The
app-wide `delivery_method = :smtp` is in [Framework-imposed host config](#framework-imposed-host-config)
(BC-073).

Callers outside this gem: MyApp ACME' `IntegrationLogMailer` and `PdfReportMailer` concern
(`include SmtpDeliverable`, `smtp_setting(:from)`; `ReportMailer`, `FreeReportMailer` through it),
`app/models/integration_log.rb:18` (reads `smtp.address` directly); myshop-globex's
`EmployeeOtpMailer` (`include SmtpDeliverable`, `SmtpConfig.setting("from")`); myshop_models'
`EmployeeMailer` (`SmtpConfig.delivery_options`, private ticket 7147, and `smtp.from` read directly) and its
seeds (`port 587`, `authentication "none"`, `enable_starttls_auto true`).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-046 | external integrations | confirmed | `test/lib/thecore_backend_commons/smtp_config_test.rb` |
| BC-047 | external integrations | confirmed | `test/lib/thecore_backend_commons/smtp_config_test.rb` |
| BC-048 | external integrations | confirmed | `test/lib/thecore_backend_commons/smtp_config_test.rb` |
| BC-049 | external integrations | confirmed | `test/lib/thecore_backend_commons/smtp_config_test.rb` |
| BC-050 | security | confirmed | `test/lib/thecore_backend_commons/smtp_config_test.rb` |
| BC-051 | host contract | confirmed | `test/mailers/smtp_deliverable_test.rb` |
| BC-052 | other | confirmed | `test/lib/thecore_backend_commons/smtp_tester_test.rb` |
| BC-053 | other | confirmed | `test/lib/thecore_backend_commons/smtp_tester_test.rb` |
| BC-054 | host contract | confirmed | `test/db/seeds_test.rb` |


**BC-046 Delivery options from the settings.** Given no `smtp` rows, when
`SmtpConfig.delivery_options`, then `{ port: 587, tls: false, enable_starttls_auto: true }`. Given
`address " smtp.example.com "`, `domain " example.com "`, then `address: "smtp.example.com"`,
`domain: "example.com"`: every string is stripped and a blank one dropped. The settings are read on
every call (no restart).

**BC-047 The port chooses the TLS mode.** Given `smtp.port` `"465"`, then `tls: true,
enable_starttls_auto: false` (also with `enable_starttls_auto "true"`); `"587"`, `"25"`, `"2525"`
→ that port, `tls: false`; no row, `""` (the seeded value), `" "` or `"abc"` → 587. Fixed in 3.19.0
(#15): before it, `""` or `"abc"` gave port `0`.

**BC-048 Credentials only with an authentication.** Given `authentication` blank, `"none"` or
`"NONE"`, then no `authentication`, `user_name` or `password` key is returned even when set;
`"plain"` → `authentication: :plain` with `user_name` and `password`; `"LOGIN"` → `:login` (the
value is downcased). Fixed in 3.19.0 (#15): before it, the case was kept (`"LOGIN"` → `:LOGIN`,
which Net::SMTP does not know).

**BC-049 STARTTLS switch.** Given a non-465 port, then `enable_starttls_auto` is `false` for
`"false"`, `"False"`, `"f"`, `"0"`, `"no"`, `"off"`, `"n"` (case-insensitive, trimmed) and `true` for
anything else (`"true"`, `"yes"`, `""`, no row). Fixed in 3.19.0 (#15): before it, `"off"` and `"n"`
kept it on.

**BC-050 The password is taken as written.** Given `password " p w "` and `authentication "plain"`,
then `password: " p w "` (never stripped; a blank one is dropped), while `user_name " u "` → `"u"`.
Fixed in 3.19.0 (#15): before it, the password was stripped (`"p w"`).

**BC-051 Mailers that include SmtpDeliverable.** Given a mailer with `include SmtpDeliverable`, when
it builds a mail and `smtp.address` is set (`"smtp.example.com"`, `port "2525"`), then the message's
delivery method is `Mail::SMTP` with `SmtpConfig.delivery_options` (`address: "smtp.example.com",
port: 2525`); with a blank address the message keeps the app's delivery method: `:smtp` in
production (BC-073), the host's own elsewhere (`:test` in test: `Mail::TestMailer`).
`smtp_setting(:from)` returns `smtp.from`'s raw value (nil when absent). Fixed in 3.19.0 (#17):
before it, `:smtp` was imposed in every environment, so a blank address meant SMTP in test and
development too.

**BC-052 The SMTP tester.** When `SmtpTester.call(recipient)`: with a blank recipient it prints
`ERROR: No recipient given.` and returns `false` (no fallback, nothing sent); with a blank
`smtp.address` it prints `ERROR: smtp.address is not configured in ThecoreSettings.` and returns
`false`; otherwise it prints address, port, domain, user name, authentication, TLS, STARTTLS and
the sender (never the password), sends a mail from `smtp.from`, else `smtp.user_name`, else
`noreply@localhost`, to the recipient with subject
`"[<main.app_name>] SMTP test — <YYYY-MM-DD HH:MM:SS Z>"` and a body naming `main.app_name`
(`"Thecore"` when blank), prints `OK: email delivered successfully.` and returns `true`; a delivery
error prints `ERROR: <Class>: <message>` (e.g.
`Errno::ECONNREFUSED: Connection refused - connect(2)`) and returns `false`. Fixed in 3.19.0 (#16):
before it, a blank recipient fell back to `myapp.default_email`, a missing one or a blank address
raised `ArgumentError`, the subject and body said MyApp and the sender fallback was
`noreply@myapp.local`.

**BC-053 The SMTP test task.** When `bin/rails thecore_backend_commons:smtp:test[you@example.com]`
(or without the argument), then it runs the tester and exits with status 1 when it returns
`false`, after its `ERROR: …` line and without a stack trace (a missing recipient or address
included). Fixed in 3.19.0 (#16): before it, a missing recipient or address aborted the task with an
`ArgumentError` and its stack trace.

**BC-054 SMTP keys are seeded blank.** Given `db/seeds.rb` on a new installation, then the rows
`smtp.from`, `address`, `port`, `domain`, `user_name`, `password`, `authentication`,
`enable_starttls_auto` exist with `raw: ""` (thecore_auth_commons ≥ 3.14.0, AUTH-014), an existing
value is never overwritten, and an existing `smtp.delivery_method` row is left untouched;
`delivery_options` then answers `{ port: 587, tls: false, enable_starttls_auto: true }` (BC-047).
Fixed in 3.19.0 (#15): before it, `smtp.delivery_method` (read by nothing) was seeded too, and the
blank rows gave `port: 0`.

## Time zone aware attributes

The `time_zone_aware(*fields)` DSL and its module functions: `TimeZoneAware`
(`app/models/concerns/time_zone_aware.rb`: `time_zone_aware`, `server_time_zone`, `localize`,
`valid_zone?`, `validate_zone`). Declared here on `PushMessage`'s `sent_at`, `received_at`, `read_at`.

Callers outside this gem: myapp (`time_zone_aware` on `Task`, `Project`, `TimeTable`,
`FreeTimeTable`, `Report`, `FreeReport`, `Assignment`, `Milestone`, `Unavailability`; the module
functions in `app/lib/analytics_extract_csv.rb`, `app/lib/punch_clock_sql.rb`,
`app/models/analytics_extract.rb`, `lib/myapp.rb`, `db/seeds.rb`); MyApp ACME (`lib/import/tasks.rb`,
`lib/import/unavailabilities.rb`, `config/initializers/push_subscriber_concern.rb`'s
`server_time_zone` action); model_driven_api (`config/initializers/time_with_zone.rb`,
`lib/model_driven_api/engine.rb`, which serialize the localized values).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-055 | host contract | confirmed | `test/models/time_zone_aware_test.rb` |
| BC-056 | data integrity | confirmed | `test/models/time_zone_aware_test.rb` |
| BC-057 | host contract | confirmed | `test/models/time_zone_aware_test.rb` |
| BC-058 | host contract | confirmed | `test/models/server_time_zone_test.rb` |
| BC-059 | host contract | confirmed | `test/models/time_zone_aware_test.rb` |


**BC-055 Declaring a field.** Given a model with a UTC datetime column `sent_at` and a string
column `sent_at_time_zone`, when its class calls `time_zone_aware :sent_at`, then instances answer
`sent_at_server_tz` and `sent_at_record_tz`, a validation runs on `sent_at_time_zone`, and both
methods are merged into the class's `json_attrs[:methods]` (a `json_attrs` class attribute is
created when missing): `PushMessage.json_attrs[:methods]` ends with `:sent_at_server_tz,
:sent_at_record_tz, :received_at_server_tz, :received_at_record_tz, :read_at_server_tz, :read_at_record_tz`.

**BC-056 Which zones are valid.** Given a `<field>_time_zone` of `nil`, `""`, `"Europe/Rome"`,
`"UTC"` or `"America/Argentina/Buenos_Aires"` (IANA identifiers, `TZInfo::Timezone`), then the
record is valid; `"Rome"`, `"Eastern Time (US & Canada)"` (Rails' friendly names), `"+02:00"`,
`"2"`, `"Mars/Base"` or `"bogus"` add error `:invalid` on that attribute. A read-only check of every
Labs backend on 2026-12-13 found only IANA values stored (`main.time_zone` and every `*_time_zone`
column), so no data migration was needed. Fixed in 3.19.0 (#31): before it, any name
`ActiveSupport::TimeZone[]` knew was valid, Rails' friendly names (`"Rome"`) included.

**BC-057 Localized values.** Given `sent_at` 2026-07-01 10:00 UTC: with `sent_at_time_zone
"America/New_York"`, `sent_at_record_tz` is `2026-07-01 06:00:00 -0400`, rendered in JSON as
`"2026-07-01T06:00:00.000-04:00"`; with a blank record zone it uses the server zone; with neither
(no `main.time_zone`) or an unknown zone it is the UTC value unchanged; `sent_at_server_tz` uses
only the server zone. A nil field gives `nil` for both.

**BC-058 The server zone.** When `TimeZoneAware.server_time_zone`, then it returns the raw value of
the `main.time_zone` row, or `nil` when absent or blank, as stored (an unknown name such as
`"Mars/Base"` is returned as is and `localize` leaves the value unshifted). The row is read directly
at most once per 60 seconds per process (`CACHE_SECONDS`, no query in between); saving or destroying
any `main` setting forgets it at once in that process (`TimeZoneAware::SettingHook`), a value written
by another process is seen within 60 s, without a restart; `TimeZoneAware.reset!` forgets it by hand.
Fixed in 3.19.0 (#32): before it, the value came from thecore_settings' `Settings.ns(:main)`, loaded
once per process, so a row created or changed after the first read was never seen until a restart.

**BC-059 The module functions.** `TimeZoneAware.localize(value, zone_name)`: `nil` value → `nil`;
`"Europe/Rome"` → `2026-07-01 12:00:00 +0200` for 10:00 UTC; blank, `"+02:00"`, `"2"` or unknown
names → the value unchanged. `valid_zone?(value)`: blank → `true`, else whether
`value` is an IANA identifier (BC-056: `"Europe/Rome"` → `true`, `"Rome"` → `false`; until 3.19.0, whether
`ActiveSupport::TimeZone[value]` existed). A model declaring a field without its `_time_zone` column
is valid and localizes `_record_tz` with the server zone.

## Default modules and base record concern

Default behaviour on every model. `ThecoreBackendCommons::DefaultModuleRegistry`
(`lib/thecore_backend_commons/default_module_registry.rb`: `register`, `registered?`, `apply_to`,
`install!`, `reset!`, `InheritedHook`), installed on `ApplicationRecord` by
`config/initializers/default_module_registry.rb`; this gem's own registrations in
`lib/thecore_backend_commons/engine.rb` (initializer `thecore_backend_commons.default_modules`,
`OWN_DEFAULT_MODULES`); `BaseApplicationRecordConcern` (`config/initializers/concern_application_record.rb`:
rich content, assets, `json_attrs`; its record-change callbacks are in
[Record-change messages](#record-change-messages)); and `ThecoreBackendCommons.smart_merge`
(`lib/thecore_backend_commons.rb`).

Callers outside this gem: model_driven_api (`config/initializers/default_json_attrs_registration.rb`
registers `ModelDrivenApiDefaultJsonAttrs`; `ModelDrivenApi.smart_merge` delegates here,
`lib/model_driven_api.rb:69`; its OpenAPI v2 text documents `append_assets`/`remove_assets`);
thecore_ui_rails_admin (`config/initializers/concern_default_navigation.rb` registers
`ThecoreUiRailsAdminDefaultNavigationConcern`; `app/models/concerns/api/user_preference.rb` calls
`smart_merge`); thecore_generators (model generator and app template mention the registry);
`smart_merge` through `ModelDrivenApi.smart_merge` in about forty `Api::` concerns of myapp,
thecore_print_commons, corporate-printers, zpl_management, check-items, measure-units; myapp's seeds
(`append_assets`/`remove_assets` through `PATCH /api/v2/projects/:id`).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-060 | host contract | confirmed | `test/lib/thecore_backend_commons/default_module_registry_test.rb`, `test/lib/thecore_backend_commons/default_module_registry_rules_test.rb` |
| BC-061 | host contract | confirmed | `test/lib/thecore_backend_commons/default_module_registry_test.rb`, `test/lib/thecore_backend_commons/default_module_registry_rules_test.rb` |
| BC-062 | host contract | confirmed | `test/lib/thecore_backend_commons/default_module_registry_test.rb`, `test/lib/thecore_backend_commons/default_module_registry_rules_test.rb` |
| BC-063 | host contract | confirmed | `test/models/base_application_record_concern_registration_test.rb` |
| BC-064 | host contract | confirmed | `test/models/base_application_record_concern_registration_test.rb` |
| BC-065 | data integrity | confirmed | `test/models/base_application_record_concern_test.rb` |
| BC-066 | data integrity | confirmed | `test/models/base_application_record_concern_test.rb` |
| BC-067 | security | confirmed | `test/models/base_application_record_concern_test.rb` |
| BC-068 | host contract | confirmed | `test/lib/smart_merge_test.rb` |


**BC-060 Registering a default module.** When `DefaultModuleRegistry.register(Mod, applies_to: ->(klass) { … })`,
then it returns `Mod` and `registered?(Mod)` is `true`; registering the same module object again
changes nothing (the first `applies_to` is kept). `applies_to` defaults to every class.

**BC-061 Every model gets the registered modules as it is defined.** Given
`install!(ApplicationRecord)` (run from `to_prepare`, idempotent: a second call prepends nothing),
when a subclass of `ApplicationRecord` is defined, then after Active Record's own `inherited` (and
any other gem's) each registered module whose `applies_to` is truthy is included, in registration
order, before the class body runs. `ApplicationRecord` itself never gets them; an STI child inherits
a module from its base class instead of including it again.

**BC-062 Applying by hand.** When `apply_to(klass)` (or `apply_to(klass, only: Mod)`, just that
module), then an abstract class gets nothing, a module already in the ancestors is not included
again, and `klass` is returned. `reset!` forgets the registrations but uninstalls nothing.

**BC-063 Which models get this gem's concerns.** Given the engine initializer (registered after
every gem's config initializers, so these two come after other gems' defaults), then
`BaseApplicationRecordConcern` is included into every named `ApplicationRecord` subclass except
`ActiveStorage::*` and `ActionText::*` (in the Dummy app: `PushMessage`, `PushSubscriber`, `User`;
not `ThecoreSettings::Setting`, an `ActiveRecord::Base`), and `ThecoreBackendCommonsUserConcern`
into the class named `User`. Classes defined before the hook (the Dummy app's `EarlyParentRecord`
and `EarlyChildRecord`, required during boot) get them at once, parents before children, once; an
anonymous class gets neither and raises nothing; re-running `to_prepare` adds nothing.

**BC-064 Default json_attrs methods.** Given a model with `BaseApplicationRecordConcern`, then its
`json_attrs` gets `methods: [:assets_paths, :rich_content_html]` merged into what is there: after
model_driven_api's `{ except: [] }` → `{ except: [], methods: [:assets_paths, :rich_content_html] }`;
a model's own concern in its class body merges on top. A class defined before the hook (the Dummy
app's `EarlyParentRecord`) gets only this gem's modules from the catch-up:
`{ methods: [:assets_paths, :rich_content_html] }`.

**BC-065 Rich content.** Given a model, then it has `has_rich_text :rich_content` (Action Text,
loaded for real in the Dummy app), and `rich_content_html` is `rich_content.body.to_html`
(`"<p>Hello <strong>world</strong></p>"` renders with its markup), or `nil` without rich content.

**BC-066 Attached assets.** Given a model, then it has `has_many_attached :assets` and
`assets_paths` is
`[{ id: <attachment id>, filename: "a.txt", content_type: "text/plain", url: "/blobs/redirect/<signed id>/a.txt" }]`
(`rails_blob_url(only_path: true)`, routes of BC-071).

**BC-067 Adding and removing assets on save.** Given a record, when it is saved with
`append_assets` (files or `{ io:, filename:, content_type: }` hashes), then after the commit they are
attached (any content type, no size limit); with `remove_assets` (attachment ids, one or an array,
integers or strings), then after the commit each of this record's attachments with that id is purged;
an id of another record's attachment is ignored. Both accessors are cleared before acting.

**BC-068 Composing json_attrs.** When `ThecoreBackendCommons.smart_merge(src, dest)`, then `src` is
deep-merged in place and returned: `{ methods: [:a, :b] }` + `{ methods: [:b, :c] }` →
`{ methods: [:a, :b, :c] }`; `{ a: 1 }` + `{ a: 2 }` → `{ a: 2 }`; `{ a: 1 }` + `{ a: nil }` →
`{ a: 1 }`; `{ except: [] }` + `{ methods: [:x] }` → `{ except: [], methods: [:x] }`;
`{ "methods" => [:a] }` + `{ methods: [:b] }` → both keys; `{ include: [{ a: 1 }] }` +
`{ include: [{ a: 2 }] }` → `{ include: [{ a: 2 }] }`; `{ only: :a }` + `{ only: [:b] }` →
`{ only: [:b] }`.

## Framework-imposed host config

What this gem sets on every host, unconditionally: `config/initializers/application_config.rb`,
`config/initializers/add_to_db_migrations.rb`, the locales (`config/locales/{en,it}.devise.custom.yml`),
the seed `main.app_name`
(`db/seeds.rb:1-2`) and the libraries `lib/thecore_backend_commons.rb` requires for everyone. The
production job adapter is thecore_background_jobs' (`test/initializers/job_handover_test.rb`).

Callers outside this gem: every host (the settings apply to all of them; their production files
leave `allowed_request_origins` commented out); spot_delivery_receipts' `test/abilities_test.rb:33-46`
loads the removed `Abilities::ThecoreBackendCommons` (its two tests go with this gem's 3.19.0); MyApp ACME'
`test/integration/pdf_custom_action_authorization_test.rb:74` relies on `delivery_method = :smtp`;
model_driven_api uses `HttpAcceptLanguage::AutoLocale` (`app/controllers/api/v2/application_controller.rb:3`)
and declares `http_accept_language` since 3.24.1; zpl_management uses `ULID.generate`
(`config/initializers/concern_endpoint_printer.rb:113`) and `active_storage_validations`' `attached:`
(`app/models/label_image.rb:8`) and declares them since 3.4.1; thecore_ui_commons ships its own
`tiered_times` locale keys; thecore_download_documents declares `csv`; myapp uses `CSV`
(`app/lib/analytics_extract_csv.rb`) without declaring `csv`. No caller of `to_tiered_times`,
`likeize`, `to_bool` or `seed_dump` was found.

Removed in 3.19.0 ([#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14),
maintainer, 2026-12-13): the no-op `config.active_storage.configure :Disk` line (BC-072), the core
extensions `Integer#to_tiered_times`, `String#likeize`, `String#to_bool`, `NilClass#to_bool` and
`NilClass.to_bool` with the `tiered_times` locale keys (`config/locales/{en,it}.yml`;
thecore_ui_commons keeps its own) (BC-075), and the empty `Abilities::ThecoreBackendCommons`
(BC-076); the ids are not reused.

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-069 | host contract | confirmed | `test/initializers/application_config_test.rb` |
| BC-070 | host contract | confirmed | `test/initializers/application_config_test.rb` |
| BC-071 | host contract | confirmed | `test/initializers/application_config_test.rb` |
| BC-073 | host contract | confirmed | `test/initializers/application_config_test.rb` |
| BC-074 | security | confirmed | `test/initializers/action_cable_origins_test.rb` |
| BC-077 | other | confirmed | `test/initializers/devise_locales_test.rb` |
| BC-078 | security | confirmed | `test/initializers/engine_migrations_test.rb` |
| BC-079 | host contract | confirmed | `test/gemspec_test.rb` |
| BC-080 | other | confirmed | `test/db/seeds_test.rb` |
| BC-084 | security | confirmed | `test/gemspec_test.rb` |
| BC-085 | host contract | confirmed | `test/initializers/action_cable_origins_test.rb` |
| BC-086 | host contract | confirmed | `test/initializers/action_cable_origins_test.rb` |
| BC-087 | security | confirmed | `test/initializers/action_cable_origins_test.rb` |
| BC-088 | security | confirmed | `test/initializers/action_cable_sibling_origins_test.rb` |
| BC-089 | host contract | confirmed | `test/initializers/action_cable_sibling_origins_test.rb` |


**BC-069 The app's sub-path.** Given `RAILS_RELATIVE_URL_ROOT` unset, then
`config.relative_url_root` is `"/"`; set, it is its value (`"/myapp"`; set to `""`, `""`).

**BC-070 The asset prefix only with an asset pipeline.** Given a host whose `config` responds to
`assets` (Sprockets, as with RailsAdmin), then `config.assets.prefix` is
`"<RAILS_RELATIVE_URL_ROOT>/assets"` with `//` squeezed (`"/assets"` when unset); a host without an
asset pipeline boots and nothing is set.

**BC-071 Active Storage routes.** Given `RAILS_RELATIVE_URL_ROOT` unset, then
`config.active_storage.routes_prefix` is `""` and the blob routes are
`/blobs/redirect/:signed_id/*filename`, `/blobs/proxy/:signed_id/*filename` and
`/blobs/:signed_id/*filename`; set, the prefix is its value. Probed in the Dummy app on 2026-12-13
with `RAILS_RELATIVE_URL_ROOT=/app` (read only: it needs a boot with the variable): the routes are
`/app/blobs/redirect/:signed_id/*filename` and the other two under `/app`, and
`rails_blob_url(only_path: true)` (`assets_paths`, BC-066) is `"/app/app/blobs/redirect/<signed id>/a.txt"`:
the sub-path twice, once from `relative_url_root` and once from the routes prefix.

**BC-073 Mail goes through SMTP in production.** Given the production environment, then
`config.action_mailer.delivery_method` is `:smtp` (this gem's initializer runs after the host's
environment files); in development and test the host's own delivery method is kept (`:test` in the
Dummy app's test environment). Fixed in 3.19.0 (#17): before it, `:smtp` was imposed in every
environment, the test one included.

**BC-074 WebSocket origins.** Given the backend at `https://backend.example`, `FRONTEND_URL` and
`ACTION_CABLE_ALLOWED_ORIGINS` unset, then `config.action_cable.allowed_request_origins` is the local
dev servers (BC-086) plus `["file://", nil]`, and a handshake with Origin `"https://backend.example"`
(the app's own: `allow_same_origin_as_host`, scheme from the request as Rails sees it behind the
proxy), `"file://"` or no Origin is accepted, and `"https://evil.example"`, `"http://evil.example"`,
`"https://frontend.example"`, `"null"` and `"chrome-extension://abc"` are refused. Given
`ACTION_CABLE_ALLOWED_ORIGINS=" https://frontend.example, http://localhost:5173/ ,,"`, then
the allowed origins are `["https://frontend.example"]`, the local dev servers, `"file://"` and `nil`
(comma-separated exact origins, trimmed, trailing `/` dropped, blanks ignored, duplicates removed):
`"https://frontend.example"` is accepted besides the default ones,
`"https://frontend.example.evil.example"` is refused. The variable is additive: given
`FRONTEND_URL=https://frontend.example` and `ACTION_CABLE_ALLOWED_ORIGINS=https://second.example`,
both origins are accepted. Fixed in 3.19.0 (#21): before it, the allowed origins were
`[/http:\/\/*/, /https:\/\/*/, /file:\/\/*/, "file://", nil]`, so any `http(s)://` page could open a
WebSocket with the user's cookie session. Changed in 3.20.0
([#44](https://github.com/gabrieletassoni/thecore_backend_commons/issues/44), maintainer,
2026-12-14): the variable is only for extra frontends, `FRONTEND_URL` and the dev servers come by
default.

**BC-077 Login failures do not tell which part was wrong.** Given Devise's messages, then
`devise.failure.user.invalid` and `devise.failure.user.not_found_in_database` are both
`"Invalid credentials or password."` (en) and `"Credenziali di accesso errate."` (it); the files also
set the password-changed mail, the sign-out link and the minimum-length strings in both languages.

**BC-078 The engine's migrations run in place.** Given a host, then this gem's `db/migrate` is
appended to `config.paths["db/migrate"]`: `bin/rails db:migrate` runs the push and Solid Cable
migrations from the gem without copying them (the Dummy app's test database is built this way);
their versions are unique across the host's migration paths (`20260908000010` placed past myapp's
`2026090800000{1..9}`, `20261213000001` for BC-031's foreign key).

**BC-079 Libraries every host gets.** Given a host bundling this gem, then `WebPush`, `SolidCable`,
`JWT`, `deep_merge` (Rails compat), `rails-i18n` and `devise-i18n` are loaded without the host
declaring them, and nothing this gem's code does not use: `ostruct`, `csv`, `ulid`, `seed_dump`,
`http_accept_language`, `active_storage_validations` and `roo` (BC-084) are not dependencies.
Their users declare them: model_driven_api 3.24.1 `http_accept_language`
([model_driven_api#14](https://github.com/gabrieletassoni/model_driven_api/issues/14)), zpl_management
3.4.1 `ulid`, `ostruct`, `active_storage_validations` ([private ticket 7149]((private ticket))),
thecore_download_documents `csv`; myapp uses `CSV` without declaring `csv` (on Ruby 3.3 it loads
the default gem, with a warning). Fixed in 3.19.0 (#33): before it, every host got `CSV`, `ULID`,
`SeedDump`, `HttpAcceptLanguage`, `ActiveStorageValidations`, `OpenStruct` and `Roo` from this gem.

**BC-080 The application name seed.** Given `db/seeds.rb` on a new installation, then
`main.app_name` is `"The Core by Gabriele Tassoni"`; an existing value is kept.

**BC-084 No spreadsheet reader.** Given the gemspec, then neither `roo`, `roo-xls` nor `spreadsheet`
is a runtime dependency (`roo-xls`'s `spreadsheet` is GPL-3.0, #9). Fixed in 3.19.0 (#34): before
it, this gem brought `roo` (`.xlsx` and `.csv`) to every host, in a "Spreadsheet import" seam whose
entries BC-081..BC-083 were deleted with it (ids not reused); the only reader,
thecore-example-items-importer, declares and requires `roo ~> 3.0` itself since 3.5.0 (private ticket 6502).

**BC-085 FRONTEND_URL's origin is accepted.** Given `FRONTEND_URL` (the variable every installer
already sets for the frontend links) =
`"https://frontend.example/app/login?x=1"`, `" HTTPS://Frontend.Example:443/ "`,
`"http://frontend.example:8081"` or `"http://frontend.example:80"`, then the first allowed origin is
respectively `"https://frontend.example"`, `"https://frontend.example"`,
`"http://frontend.example:8081"`, `"http://frontend.example"` (scheme and host lowercased, default
port and path dropped, as browsers send `Origin`) and a handshake with it is accepted, while
`"http://frontend.example"`, `"https://frontend.example:8443"` and
`"https://frontend.example.evil.example"` are refused for `https://frontend.example`. Given
`FRONTEND_URL` unset, `""`, `"   "`, `"frontend.example"`, `"ftp://frontend.example"`, `"https://"`,
`"http://exa mple.com"` or `"not a url"`, then nothing is added for it and a warning naming
`FRONTEND_URL` is logged at boot. New in 3.20.0
([#44](https://github.com/gabrieletassoni/thecore_backend_commons/issues/44), maintainer, 2026-12-14).

**BC-086 Local frontend dev servers are accepted.** Given any configuration, then
`http://localhost:5173`, `http://localhost:3000`, `http://localhost:8080`, `http://127.0.0.1:5173`,
`http://127.0.0.1:3000` and `http://127.0.0.1:8080` are allowed origins (a frontend developer runs
the frontend locally against any backend), and `http://localhost:4000`, `https://localhost:5173`
and `http://localhost` are refused. New in 3.20.0
([#44](https://github.com/gabrieletassoni/thecore_backend_commons/issues/44), maintainer, 2026-12-14).

**BC-087 Behind a proxy the origin of Rails' `request.base_url` is accepted.** Given a handshake
reaching the backend at `Host: backend:3000` over plain HTTP with `X-Forwarded-Host: backend.example`
and `X-Forwarded-Proto: https`, then Origin `"https://backend.example"` is accepted (it is
`request.base_url`, `CableConnectionConcern#allow_request_origin?`), `"http://backend.example"` and
`"https://evil.example"` are refused; without the forwarded headers `"http://backend:3000"` is the
app's own origin and `"https://backend.example"` is refused. Rails' own reading of the headers is
followed (no trust added: `config.hosts`, where the host sets it, still applies; a browser cannot set
them on a cross-site WebSocket). New in 3.20.0
([#44](https://github.com/gabrieletassoni/thecore_backend_commons/issues/44), maintainer, 2026-12-14).

**BC-088 Sibling subdomains of the backend's host are accepted.** Given the backend reached at
`https://myapp3dev-acme-admin.labs.example.com` (Rails' `request.scheme` and `request.host`,
`X-Forwarded-Host`/`X-Forwarded-Proto` as Rails reads them) and nothing configured, then
`"https://myapp3dev-acme-default.labs.example.com"`, `"https://myapp3dev-acme-user.labs.example.com"`
and `"https://myapp3dev-acme-user.labs.example.com:8443"` are accepted (a subdomain of the parent
domain `labs.example.com`, the host minus its first label, on a dot boundary, any port), and
`"http://myapp3dev-acme-user.labs.example.com"` (other scheme), `"https://evil.example"`,
`"https://labs.example.com"`, `"https://xlabs.example.com"`,
`"https://evil-labs.example.com.attacker.io"`, `"https://user.labs.example.com.attacker.io"`,
`"null"` and `"https://a b.labs.example.com"` are refused. Given `http://myapp.acme.lan`, then
`"http://planner.acme.lan"` is accepted and `"https://planner.acme.lan"` refused. Given a request at
`Host: backend:3000` with `X-Forwarded-Host: api.acme.it` and `X-Forwarded-Proto: https`, then
`"https://planner.acme.it"` is accepted and `"https://planner.evil.it"` refused. Given the backend
reached at `10.0.0.5`, `[fd00::5]`, `backend` (single label) or `acme.it` (the parent would be a TLD),
then no sibling rule applies (`"https://10.0.0.6"`, `"https://[fd00::6]"`, `"https://frontend"`,
`"https://evil.it"` refused). New in 3.21.0
([#45](https://github.com/gabrieletassoni/thecore_backend_commons/issues/45), maintainer, 2026-12-14):
one backend with several frontends on sibling subdomains works with no configuration; the WebSocket
is authenticated by the user's token anyway, the origin check is defence against other sites.

**BC-089 FRONTEND_URL may list several frontends.** Given
`FRONTEND_URL="https://one.example/app, https://two.example:8443 ,nope"`, then the first allowed
origins are `"https://one.example"` and `"https://two.example:8443"`, both accepted, and a warning
names `FRONTEND_URL "nope"`. New in 3.21.0
([#45](https://github.com/gabrieletassoni/thecore_backend_commons/issues/45), maintainer, 2026-12-14).

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_backend_commons#12, 2026-12-06) per thecore ADR 0014, extended by the full
draft of 2026-12-13.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `config/initializers/concern_cable_connection.rb` `defined?(::JsonWebToken)` (model_driven_api), until 3.16 | WebSocket connection authentication | B | replaced by the JWT decoder extension point `ThecoreBackendCommons.jwt_decoder` (`lib/thecore_backend_commons/jwt_decoder.rb`, default HS256 verify); default and registered decoder tested here (BC-012, BC-014); model_driven_api registers its `JsonWebToken.decode` in its Phase A (model_driven_api#9), released and taken by the hosts as a pair |
| `config/initializers/concern_cable_connection.rb` `User.column_names.include?("access_token_digest")` / `("encrypted_access_token")` | WebSocket connection authentication | C | host contract: thecore-example-overrides' m2m columns (SHA-256 digest, legacy bcrypt), each optional; the Dummy app's `users` has neither, `test/channels/application_cable/m2m_token_test.rb` adds them per case: neither, only legacy, only digest, both (BC-008, BC-010; #43) |
| `config/initializers/application_config.rb:5` `Rails.application.config.respond_to?(:assets)` | Framework-imposed host config | C | host contract: the host's asset pipeline (Sprockets for RailsAdmin, or none), no asset gem declared (thecore_generators#30); present and absent cases tested in `test/initializers/application_config_test.rb` (BC-070) |
| `config/initializers/after_initialize.rb:4` `ApplicationCable::Connection` (unguarded: the host must define it) | WebSocket connection authentication | C | host contract: the host's `ApplicationCable::Connection`, into which `CableConnectionConcern` is included (BC-001); the Dummy app's `test/dummy/app/channels/application_cable/connection.rb`; kept a host contract (maintainer, 2026-12-13), thecore_generators writes both files |
| `app/channels/activity_log_channel.rb:4`, `app/channels/push_notification_channel.rb:1` `ApplicationCable::Channel` (unguarded superclass) | Record-change messages, Web Push | C | host contract: the host's `ApplicationCable::Channel` (thecore_generators writes it); the Dummy app's `test/dummy/app/channels/application_cable/channel.rb` |
| `config/initializers/default_module_registry.rb:8` `install!(ApplicationRecord)`, `lib/thecore_backend_commons/engine.rb:25` `ApplicationRecord.descendants`; `app/models/push_*.rb` `< ApplicationRecord` (unguarded) | Default modules and base record concern | C | host contract: the host's `ApplicationRecord` (`primary_abstract_class`); the Dummy app's `test/dummy/app/models/application_record.rb` |
| `config.assets` stub in `test/dummy/config/application.rb` | (thecore_background_jobs' jobs monitor) | C | host contract: the host's asset pipeline, which Mission Control - Jobs configures unguarded at boot; settled by thecore_background_jobs (BGJ-010, every host has Sprockets through thecore_ui_rails_admin) |
| `has_rich_text` stub in `test/dummy/config/application.rb` (until 3.19.0) | Default modules and base record concern | — | not an integration (Action Text is Rails), a test stub: removed by [#41](https://github.com/gabrieletassoni/thecore_backend_commons/issues/41) (maintainer, 2026-12-13): Action Text is loaded in the Dummy app and BC-065 is tested for real |
| `test/dummy/app/models/user.rb` (the Dummy app's own `User`, shadowing thecore_auth_commons') | WebSocket connection authentication, Web Push | — | not a guard: thecore_auth_commons is in the closure; removed by [#35](https://github.com/gabrieletassoni/thecore_backend_commons/issues/35) (maintainer, 2026-12-13): the Dummy app uses thecore_auth_commons' real `User`, its tables built by the engines' own migrations (`test/test_helper.rb`, no `schema.rb`), with a host-style Devise initializer (`test/dummy/config/initializers/devise.rb`, kind C) |

Not integrations: `TimeZoneAware`'s `respond_to?(:json_attrs)` (a class attribute this gem's own
`BaseApplicationRecordConcern` also defines); `CableConnectionConcern`'s `env["warden"]&.user` and
`catch(:warden)` (Warden and Devise come through thecore_auth_commons); the constants of the
dependency closure named unguarded (`ThecoreSettings::Setting`, `::Settings`, `Thecore::Seed` in
`db/seeds.rb`, `CanCan::Ability`, `User`, `BCrypt`, `JWT`, `WebPush`, `Mail`,
`ThecoreBackgroundJobs`). The Dummy app's Gemfile adds only `pg`, `minitest` and
`minitest-reporters`: no shipped code needs a gem missing from the gemspec. Since 3.19.0 (#33, #34) the gemspec declares nothing this gem's code does not use (BC-079, BC-084). No dead branch
(kind D) was found.
