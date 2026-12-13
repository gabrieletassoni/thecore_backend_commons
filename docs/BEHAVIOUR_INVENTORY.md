# Behaviour inventory: thecore_backend_commons

- **ATOM**: thecore_backend_commons, release line 3 (3.18.0)
- **Last full audit**: 2026-12-13 (3.18.0)
- **Seams**: [WebSocket connection authentication](#websocket-connection-authentication) · [Record-change messages](#record-change-messages) · [Web Push](#web-push) · [Solid Cable adapter and install generator](#solid-cable-adapter-and-install-generator) · [SMTP settings and tester](#smtp-settings-and-tester) · [Time zone aware attributes](#time-zone-aware-attributes) · [Default modules and base record concern](#default-modules-and-base-record-concern) · [Framework-imposed host config](#framework-imposed-host-config) · [Spreadsheet import](#spreadsheet-import)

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
thecore_settings 3.7.2, jwt 3.4.0, web-push 3.1.0, solid_cable 4.1.0, roo 3.0.0), unless an entry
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
and MyTask IMAS), written by thecore_generators' `lib/templates/app_template.rb:220`; the channels
that rely on `current_user` (this gem's two, thecore_ui_rails_admin's `GeneralComputationChannel`);
the m2m column `users.encrypted_access_token` from thecore-spot-overrides (present in the hosts'
`db/schema.rb`); the frontends, which connect to `/cable?token=<jwt>` per `docs/frontend/action-cable.md`;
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
| BC-008 | security | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-009 | security | disputed: [#19](https://github.com/gabrieletassoni/thecore_backend_commons/issues/19) | |
| BC-010 | host contract | confirmed | `test/channels/application_cable/connection_test.rb` |
| BC-011 | security | disputed: [#19](https://github.com/gabrieletassoni/thecore_backend_commons/issues/19) | |
| BC-012 | security | disputed: [#18](https://github.com/gabrieletassoni/thecore_backend_commons/issues/18) | existing, not id-named: `test/channels/application_cable/connection_test.rb` |
| BC-013 | security | disputed: [#18](https://github.com/gabrieletassoni/thecore_backend_commons/issues/18) | |
| BC-014 | host contract | confirmed | `test/channels/application_cable/jwt_decoder_test.rb` |
| BC-015 | security | disputed: [#20](https://github.com/gabrieletassoni/thecore_backend_commons/issues/20) | existing, not id-named: `test/channels/application_cable/connection_test.rb` |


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

**BC-008 An m2m token connects as its user.** Given the `users` table has `encrypted_access_token`
and a user whose digest is `BCrypt::Password.create("m2m-secret")`, when it connects with
`?token=m2m-secret`, then `current_user` is that user; once the user is locked, the same token is
rejected.

**BC-009 A corrupt m2m digest hides the users after it.** *Today*: Given two users with
`encrypted_access_token`, the first scanned holding `"not-a-bcrypt"` and the second
`BCrypt::Password.create("m2m-secret")`, when it connects with `?token=m2m-secret`, then the
connection is rejected; after the first user's digest is made a valid bcrypt, the same token
connects as the second user. *Intended* (maintainer, 2026-12-13, [#19](https://github.com/gabrieletassoni/thecore_backend_commons/issues/19)): a corrupt digest skips only that user: the same token connects as the second user at once.

**BC-010 No m2m column, no m2m step.** Given a `users` table without `encrypted_access_token` (the
Dummy app's, any host without thecore-spot-overrides), when it connects with any token, then only
the JWT step runs, and the transaction is not aborted by a missing column.

**BC-011 Every token is tried as an m2m token first.** *Today*: Given the `users` table has
`encrypted_access_token`, when it connects with a JWT, then the token is first bcrypt-compared with
every user's non-nil digest (no match), then decoded as a JWT: a valid JWT still connects. *Intended* (maintainer, 2026-12-13, [#19](https://github.com/gabrieletassoni/thecore_backend_commons/issues/19)): a token shaped like a JWT (three dot-separated base64url parts) skips the m2m scan and goes straight to the JWT decoder; any other token is bcrypt-compared as today.

**BC-012 The default JWT check.** *Today*: Given no decoder registered (the default, HS256 with the secret
of BC-013) and a user with id `U`, when it connects with `?token=` and: a token signed HS256 with
the secret carrying `user_id: U` → connected; `user_id: "U"` (a string) → connected; no `exp` →
connected (it never expires); `exp` in the past → rejected; `nbf` one hour ahead → rejected; signed
with another secret → rejected; `alg: none` → rejected; HS512 with the same secret → rejected; no
`user_id` (e.g. `sub: U`) → rejected; `user_id` of no user → rejected. *Intended* (maintainer, 2026-12-13, [#18](https://github.com/gabrieletassoni/thecore_backend_commons/issues/18)): the default decoder requires `exp` (`required_claims: ["exp"]`): a token without `exp` is rejected; every other case as above.

**BC-013 The default decoder's secret.** *Today*: Given `Rails.application.credentials.secret_key_base` is
blank, then the default decoder uses `ENV["SECRET_KEY_BASE"]`; with that unset too,
`ThecoreBackendCommons.decode_jwt(token)` returns `nil` for every token and every JWT connection is
rejected. *Intended* (maintainer, 2026-12-13, [#18](https://github.com/gabrieletassoni/thecore_backend_commons/issues/18)): the default decoder uses `Rails.application.secret_key_base` (credentials, `ENV["SECRET_KEY_BASE"]`, or development's generated `tmp/local_secret.txt`).

**BC-014 A registered decoder decides.** Given
`ThecoreBackendCommons.jwt_decoder = ->(token) { … }` (process-wide; model_driven_api sets
`JsonWebToken.decode`), when it connects with `?token=x`, then: the decoder returns
`{ "user_id" => U }` or `{ user_id: U }` → connected as `U` (indifferent access); it raises (e.g.
`"Token is invalidated by new login"`) → rejected, even for a token the default would accept; it
returns `nil` or an Array → rejected. `decode_jwt` never raises: any `StandardError` from the
decoder becomes `nil`.

**BC-015 A locked user is refused at connect only.** *Today*: Given a user found by JWT or m2m token with
`active_for_authentication?` false (thecore_auth_commons' `User`: `locked: true`), when it
connects, then the connection is rejected. A connection opened before the lock stays open until it
drops (read only: Action Cable authenticates only on connect). *Intended* (maintainer, 2026-12-13, [#20](https://github.com/gabrieletassoni/thecore_backend_commons/issues/20)): when a `User` becomes locked (`after_commit` on `locked` turning `true`, in `ThecoreBackendCommonsUserConcern`), `ActionCable.server.remote_connections.where(current_user: user).disconnect` closes the connections they have open; the connect-time refusal stays.

## Record-change messages

Announcements on the shared `"messages"` room that a record changed: `ThecoreBackendCommons::ActivityLog`
(`lib/thecore_backend_commons/activity_log.rb`: `enabled?`, `reset!`, `message`, `broadcast`,
`SettingHook`, included into `ThecoreSettings::Setting` by `config/initializers/activity_log.rb`),
the callbacks `validation_ko` / `message_ok` / `message_ko` / `broadcast_record_change` of
`BaseApplicationRecordConcern` (`config/initializers/concern_application_record.rb`), the channel
`ActivityLogChannel` (`app/channels/activity_log_channel.rb`; `unsubscribed` is empty) and the seed
`action_cable.broadcast_record_changes = "false"` (`db/seeds.rb:29`). Which models carry the
callbacks is in [Default modules and base record concern](#default-modules-and-base-record-concern).

Callers outside this gem: MyTask IMAS' `test/integration/record_change_broadcast_test.rb`;
mytrack-default's migration `20261203120000_enable_activity_log_broadcast.rb` (turns the setting on
for the on-demand inventory); the other users of the `"messages"` room, which broadcast their own
topics there and subscribe through `ActivityLogChannel`: thecore_tcp_debug
(`lib/root_actions/tcp_debug.rb:31`, `app/assets/javascripts/main_tcp_debug.js:7`; in nine of the
ten hosts) and thecore-tracker-tracks (`lib/thecore_tracker_tracks.rb:120`,
`app/models/concerns/endpoints/track.rb:123` and `:302`, `main_rfid_debug.js`, `main_rfid_check.js`;
mytrack-default and the four mywarehouse hosts); the frontends per `docs/frontend/action-cable.md`.

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-016 | security | confirmed | existing, not id-named: `test/models/record_change_broadcast_test.rb`, `test/channels/activity_log_channel_test.rb` |
| BC-017 | security | confirmed | existing, not id-named: `test/models/record_change_broadcast_test.rb` |
| BC-018 | other | confirmed | existing, not id-named: `test/models/record_change_broadcast_test.rb` |
| BC-019 | security | confirmed | existing, not id-named: `test/models/record_change_broadcast_test.rb` |
| BC-020 | data integrity | confirmed | existing, not id-named: `test/models/record_change_broadcast_test.rb` |
| BC-021 | data integrity | disputed: [#23](https://github.com/gabrieletassoni/thecore_backend_commons/issues/23) | existing, not id-named: `test/models/record_change_after_rollback_test.rb`, `test/channels/solid_cable_delivery_test.rb` |
| BC-022 | data integrity | confirmed | existing, not id-named: `test/models/record_change_after_rollback_test.rb` |
| BC-023 | data integrity | confirmed | existing, not id-named: `test/models/record_change_broadcast_failure_test.rb` |
| BC-024 | security | disputed: [#22](https://github.com/gabrieletassoni/thecore_backend_commons/issues/22) | existing, not id-named: `test/models/record_change_broadcast_test.rb` |
| BC-025 | security | confirmed | existing, not id-named: `test/channels/activity_log_channel_test.rb` |
| BC-026 | other | confirmed | existing, not id-named: `test/channels/activity_log_channel_test.rb` |
| BC-027 | host contract | disputed: [#24](https://github.com/gabrieletassoni/thecore_backend_commons/issues/24) | |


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

**BC-021 A failed validation is announced after its transaction.** *Today*: Given broadcasting is on, when a
save fails validation, then one message `success: false, valid: false, errors: ["Endpoint can't be blank"]`
(full messages, de-duplicated) leaves after the save's rollback, with `action: :create` for a new
record and `:update` otherwise; inside an outer transaction it leaves when that one commits or rolls
back; a plain `valid?` outside any transaction announces at once, once per call (two `valid?` → two
messages). With Solid Cable it reaches the client as `valid: false`. *Intended* (maintainer, 2026-12-13, [#23](https://github.com/gabrieletassoni/thecore_backend_commons/issues/23)): only a failed save (`save`, `save!`, `create`, `update`) announces `valid: false`, after its rollback as above; a bare `valid?` or `invalid?` announces nothing.

**BC-022 A save rolled back for another reason.** Given broadcasting is on, when a valid save is
rolled back (an exception or `ActiveRecord::Rollback` in the transaction), then the message is
`success: false, valid: true, errors: []` with the action detected from the transaction.

**BC-023 A message that cannot be sent never fails the change.** Given broadcasting is on and
`ActionCable.server.broadcast` raises, when a record is saved, updated, destroyed, fails validation
or is rolled back, then the change behaves as without broadcasting (committed, or `false` with its
errors), one error line
`[ActivityLog] record-change message not sent for <Model>#<id>: <Class>: <message>` is logged and
`Rails.error.report(e, handled: true, context: { model:, id: })` is called once per message.

**BC-024 Users and roles are never announced.** *Today*: Given broadcasting is on, when a record whose class
name is exactly `"User"` or `"Role"` changes, then nothing is broadcast. *Intended* (maintainer, 2026-12-13, [#22](https://github.com/gabrieletassoni/thecore_backend_commons/issues/22)): a class attribute `broadcast_record_changes` (default `true`) that any model or ATOM can set to `false`, inherited by subclasses; `User` and `Role` have it `false`, so `Admin < User` is not announced either.

**BC-025 Who may subscribe.** Given broadcasting is on, when any connection (any authenticated user;
the channel itself does not look at `current_user`) subscribes to `ActivityLogChannel`, then it
streams `"messages"` and receives every record-change message and every other message broadcast to
that room. When off, the subscription is rejected.

**BC-026 The ping answers the sender only.** Given a subscription, when the client sends
`{ "namespace": "subscriptions", "message": "ping", "topic": "t" }`, then only that client receives
`{ "message": "ActionCable is connected and received: ping", "topic": "t" }` (`"general"` when
`topic` is blank); any other `namespace` gets no answer.

**BC-027 Other ATOMs share the room.** *Today*: Given thecore_tcp_debug or thecore-tracker-tracks broadcasts
`{ topic: :tcp_debug | :rfid_debug | :rfid_raw_tag_reading, … }` to `"messages"`, then their pages
receive it only through an `ActivityLogChannel` subscription, i.e. only where
`broadcast_record_changes` is on (BC-016); mytrack-default turns it on by migration for this reason. *Intended* (maintainer, 2026-12-13, [#24](https://github.com/gabrieletassoni/thecore_backend_commons/issues/24)): thecore_tcp_debug ([thecore_tcp_debug#3](https://github.com/gabrieletassoni/thecore_tcp_debug/issues/3)) and thecore-tracker-tracks ([Odoo 7148](https://odoo.labs.bancolini.com/odoo/project.task/7148)) get their own admin-only channel, released first as a pair with this gem; `ActivityLogChannel` and `"messages"` carry only record-change messages and the ping, no other ATOM shares the room, and those consoles work whatever `broadcast_record_changes` holds.

## Web Push

Browser push notifications with VAPID. Models `PushSubscriber` (`app/models/push_subscriber.rb`:
`subscribe_for`, `active`, `expire!`) and `PushMessage` (`app/models/push_message.rb`); the user side
`ThecoreBackendCommonsUserConcern` (`config/initializers/concern_user.rb`, its commented-out
`to_prepare` block is dead text); `ThecoreBackendCommons::PushNotificationService`
(`lib/thecore_backend_commons/push_notification_service.rb`); `PushDispatchJob`
(`app/jobs/push_dispatch_job.rb`); `PushNotificationChannel` (`app/channels/push_notification_channel.rb`);
the `vapid` seeds (`db/seeds.rb:15-24`); the migrations `20260616000001`, `20260616000002`,
`20260625000001`, `20260629000001`, `20260908000010`. The time zone columns of `PushMessage` are
in [Time zone aware attributes](#time-zone-aware-attributes).

Callers outside this gem: model_driven_api's `Endpoints::PushSubscriber`
(`app/models/endpoints/push_subscriber.rb`: `vapid_public_key` reads `vapid.public_key`,
`subscribe` calls `subscribe_for`, `send_push` single calls `PushNotificationService.dispatch`,
`send_push` bulk and `broadcast_push` write `PushMessage.insert_all` and enqueue
`PushDispatchJob.perform_later(id)`, `acknowledge` sets `received_at`/`read_at`), its
`ModelDrivenApiPushSubscriber`/`ModelDrivenApiPushMessage` json_attrs and `raw_sql_grants.rb`;
thecore_ui_rails_admin's root action `push_notification_test` (`lib/root_actions/push_notification_test.rb`,
creates messages and calls `dispatch`) and its RailsAdmin concerns for both models; MyTask IMAS'
`config/initializers/push_subscriber_concern.rb` (the `server_time_zone` custom action on
`Endpoints::PushSubscriber`); the frontends, per `docs/frontend/action-cable.md`. Nothing outside
this gem's tests calls `PushNotificationChannel.broadcast_to`.

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-028 | data integrity | confirmed | existing, not id-named: `test/models/push_subscriber_test.rb` |
| BC-029 | data integrity | confirmed | existing, not id-named: `test/models/push_subscriber_test.rb` |
| BC-030 | data integrity | disputed: [#28](https://github.com/gabrieletassoni/thecore_backend_commons/issues/28) | existing, not id-named: `test/models/push_message_test.rb` |
| BC-031 | data integrity | disputed: [#28](https://github.com/gabrieletassoni/thecore_backend_commons/issues/28) | existing, not id-named: `test/models/push_message_test.rb` |
| BC-032 | host contract | disputed: [#28](https://github.com/gabrieletassoni/thecore_backend_commons/issues/28) | existing, not id-named: `test/models/base_application_record_concern_registration_test.rb` |
| BC-033 | external integrations | disputed: [#27](https://github.com/gabrieletassoni/thecore_backend_commons/issues/27) | existing, not id-named: `test/services/push_notification_service_test.rb` |
| BC-034 | external integrations | confirmed | existing, not id-named: `test/services/push_notification_service_test.rb` |
| BC-035 | external integrations | disputed: [#29](https://github.com/gabrieletassoni/thecore_backend_commons/issues/29) | |
| BC-036 | data integrity | disputed: [#27](https://github.com/gabrieletassoni/thecore_backend_commons/issues/27) | existing, not id-named: `test/services/push_notification_service_test.rb` |
| BC-037 | external integrations | disputed: [#29](https://github.com/gabrieletassoni/thecore_backend_commons/issues/29) | |
| BC-038 | host contract | confirmed | existing, not id-named: `test/jobs/push_dispatch_job_test.rb` |
| BC-039 | security | disputed: [#30](https://github.com/gabrieletassoni/thecore_backend_commons/issues/30) | existing, not id-named: `test/channels/push_notification_channel_test.rb` |
| BC-040 | host contract | disputed: [#25](https://github.com/gabrieletassoni/thecore_backend_commons/issues/25) | existing, not id-named: `test/channels/push_notification_channel_test.rb` |
| BC-041 | external integrations | disputed: [#26](https://github.com/gabrieletassoni/thecore_backend_commons/issues/26) | |
| BC-042 | data integrity | confirmed | |


**BC-028 Subscribing a browser.** Given a user, when
`PushSubscriber.subscribe_for(user, endpoint: "https://e/1", p256dh: "k", auth: "a", user_agent: "ua")`,
then a row with those values and `expired_at: nil` is returned. Called again with the same endpoint
(by the same or another user), the same row is updated: `user` becomes the caller, `p256dh`, `auth`
and `user_agent` take the new values (`nil` when omitted) and `expired_at` is cleared. A blank
endpoint raises `ActiveRecord::RecordInvalid` "Endpoint can't be blank"; a nil user "User must
exist"; endpoints are unique (index and validation).

**BC-029 Active and expired subscribers.** Given subscribers, then `PushSubscriber.active` returns
those with `expired_at: nil`; `subscriber.expire!` sets `expired_at` to now.

**BC-030 A push message.** *Today*: Given a subscriber, then a `PushMessage` needs `title`, `body` and
`push_subscriber`; `sender` (`sender_user_id`) is optional and is not checked against `users`
(`999999999` is valid); `message_type` defaults to `"communication"` and accepts any string.
Destroying the subscriber destroys its messages; destroying a user destroys their subscribers (and
so their messages) and every message they sent (`sent_push_messages`), also in other users' lists. *Intended* (maintainer, 2026-12-13, [#28](https://github.com/gabrieletassoni/thecore_backend_commons/issues/28)): destroying a user nullifies `sender_user_id` on the messages they sent (`dependent: :nullify`), so the recipients keep them; the rest as above (`message_type` stays free text).

**BC-031 The push tables.** *Today*: Given the engine's migrations, then `push_subscribers` has `user_id`
(not null), `endpoint` (text, not null, unique index), `p256dh`, `auth`, `user_agent`, `expired_at`;
`push_messages` has `push_subscriber_id` (not null), `title` (not null), `body` (not null), `url`,
`icon`, `sent_at`, `received_at`, `read_at`, `sender_user_id` (indexed), `message_type` (not null,
default `"communication"`) and `sent_at_time_zone`, `received_at_time_zone`, `read_at_time_zone`;
no foreign key constraints. *Intended* (maintainer, 2026-12-13, [#28](https://github.com/gabrieletassoni/thecore_backend_commons/issues/28)): as above, plus a foreign key `push_messages.push_subscriber_id → push_subscribers` `ON DELETE CASCADE`, added by a new migration that first deletes orphan `push_messages`; `user_id` and `sender_user_id` stay without a foreign key.

**BC-032 Users get their push associations.** *Today*: Given the host's model named exactly `User`, then it
has `push_subscribers` (`dependent: :destroy`) and `sent_push_messages` (`class_name: "PushMessage"`,
`foreign_key: :sender_user_id`, `dependent: :destroy`); no other model gets them. *Intended* (maintainer, 2026-12-13, [#28](https://github.com/gabrieletassoni/thecore_backend_commons/issues/28)): `sent_push_messages` is `dependent: :nullify` (BC-030).

**BC-033 Sending a push.** *Today*: Given a subscriber and a message, when
`PushNotificationService.dispatch(subscriber, message)`, then `WebPush.payload_send` is called with
`endpoint`, `p256dh`, `auth` of the subscriber, `message:` the JSON of
`{ id, title, body, sent_at: <created_at ISO 8601>, type: <message_type>, url, icon }` without nil
keys, and `vapid: { public_key:, private_key:, subject: "mailto:<vapid.contact_email>" }`
(`"mailto:admin@example.com"` when blank; keys `nil` when unset); on success `sent_at` is set to now
and the message is returned. The VAPID settings are read on every dispatch. *Intended* (maintainer, 2026-12-13, [#27](https://github.com/gabrieletassoni/thecore_backend_commons/issues/27)): the subject falls back to `smtp.from` when `vapid.contact_email` is blank, then to `admin@example.com`; `sent_at` stays the message's `created_at`.

**BC-034 An expired subscription is retired.** Given the push service answers with
`WebPush::ExpiredSubscription` or `WebPush::InvalidSubscription`, when `dispatch`, then the
subscriber gets `expired_at`, the message keeps `sent_at: nil`, and pruning still runs.

**BC-035 Any other failure is only logged.** *Today*: Given `WebPush.payload_send` raises anything else
(`WebPush::ResponseError` 500, `WebPush::Unauthorized` 403, a refused connection, missing VAPID keys),
when `dispatch`, then `Rails.logger.error("[PushNotificationService] dispatch failed: <message>")`,
the message is returned with `sent_at: nil`, the subscriber is not expired, pruning is skipped and
nothing is raised. *Intended* (maintainer, 2026-12-13, [#29](https://github.com/gabrieletassoni/thecore_backend_commons/issues/29)): `dispatch` still logs and returns the message, but `PushDispatchJob` raises when, after `dispatch`, the message is still unsent and the subscriber not expired, so thecore_background_jobs' failure policy records it (jobs monitor, `THECORE_JOB_RETRIES`).

**BC-036 Old messages are pruned.** *Today*: Given `vapid.max_messages_per_subscriber` and a subscriber with
more messages than the limit, when `dispatch` finishes (sent or expired), then the oldest by
`created_at` are deleted (`delete_all`, no callbacks) down to the limit, the dispatched one included
when it is among the oldest: `"2"` with four messages leaves two; no row → 500; `""` or `"abc"` →
limit 0, every message of the subscriber is deleted. *Intended* (maintainer, 2026-12-13, [#27](https://github.com/gabrieletassoni/thecore_backend_commons/issues/27)): blank, non-numeric or below 1 (`""`, `"abc"`, `"0"`) → the default 500.

**BC-037 Expired subscribers are not skipped.** *Today*: Given an expired subscriber, when `dispatch` or
`PushDispatchJob.perform_now(id)` runs for one of its messages, then the Web Push is still attempted. *Intended* (maintainer, 2026-12-13, [#29](https://github.com/gabrieletassoni/thecore_backend_commons/issues/29)): `dispatch` skips an expired subscriber: no Web Push is attempted and the message is returned with `sent_at: nil` (the job does not raise for it).

**BC-038 The dispatch job.** Given a `PushMessage` id, when `PushDispatchJob.perform_now(id)`, then
`PushNotificationService.dispatch(message.push_subscriber, message)` is called; for an id with no
message nothing happens. The job is queued on `ThecoreBackgroundJobs.queue_name(:default)`
(`"notset_default"` without `COMPOSE_PROJECT_NAME`).

**BC-039 Who may listen to a subscriber.** *Today*: Given a connected user, when they subscribe to
`PushNotificationChannel` with: `subscriber_id` of their own active subscriber → streams
`"push_notifications_subscriber_<id>"`; `subscriber_id` of another user's, an expired or a missing
subscriber → confirmed, no stream; `user_id` equal to theirs (compared with `to_i`: `"<id>abc"`
matches) → one stream per active subscriber they have at that moment; another `user_id` → confirmed,
no stream; both parameters → `subscriber_id` decides; neither → confirmed, no stream. *Intended* (maintainer, 2026-12-13, [#30](https://github.com/gabrieletassoni/thecore_backend_commons/issues/30)): `user_id` is compared as strings (`params[:user_id].to_s == current_user.id.to_s`): `"<id>abc"` → confirmed, no stream.

**BC-040 Broadcasting to a subscriber's stream.** *Today*: Given a subscriber and a message, when
`PushNotificationChannel.broadcast_to(subscriber, message)`, then
`"push_notifications_subscriber_<subscriber.id>"` receives `message.as_json` (every column: `id`,
`push_subscriber_id`, `title`, `body`, `url`, `icon`, `message_type`, `sender_user_id`, `sent_at`,
`received_at`, `read_at`, the three `_time_zone` columns, `created_at`, `updated_at`). This replaces
Action Cable's `Channel.broadcast_to`. Nothing in the ecosystem calls it, and `dispatch` does not
broadcast. *Intended* (maintainer, 2026-12-13, [#25](https://github.com/gabrieletassoni/thecore_backend_commons/issues/25)): `PushNotificationService.dispatch` broadcasts the Web Push payload of BC-033 (`id, title, body, sent_at, type, url, icon`, nil keys dropped) to `"push_notifications_subscriber_<id>"` after every Web Push attempt, successful or failed, through a new method (e.g. `broadcast_message`); `broadcast_to` is no longer overridden, so Action Cable's own works again.

**BC-041 VAPID keys are seeded once.** *Today*: Given `db/seeds.rb`, when it runs on an installation without
a non-blank `vapid.public_key`, then a new pair is generated with `WebPush.generate_key` and saved
with `save_setting` (`public_key` 88 characters, `private_key` 44), printing
`"  Generated new VAPID key pair"`; `contact_email` (`""`) and `max_messages_per_subscriber`
(`"500"`) are written only when their row is absent. Run again, nothing changes. With a blank
`public_key` and an existing `private_key`, the new public key is written and the old private key
kept (`save_setting` never overwrites a value). *Intended* (maintainer, 2026-12-13, [#26](https://github.com/gabrieletassoni/thecore_backend_commons/issues/26)): when `vapid.public_key` is blank, both keys of the new pair are written directly (not through `save_setting`) and the seed prints that every browser must re-subscribe.

**BC-042 Regenerating the keys orphans the browsers.** Given subscribers registered with the old
public key, when the VAPID pair changes, then every push to them fails (read only: the browsers must
re-subscribe; `CLAUDE.md` rule).

## Solid Cable adapter and install generator

Action Cable's production adapter: Solid Cable on the app's own database. `require "solid_cable"`
in `lib/thecore_backend_commons.rb`, the migration `db/migrate/20261205000001_create_solid_cable_tables.rb`
(run from the engine's path, BC-078), and the generator `thecore_backend_commons:install`
(`lib/generators/thecore_backend_commons/install/install_generator.rb`, template `templates/cable.yml`).

Callers outside this gem: every host's `config/cable.yml` (the ten clones and MyTask IMAS, all with
this exact content and its "Written by …" header); thecore_generators' `lib/templates/app_template.rb`
(writes the same file at `:198`, compared byte for byte with this template by its tests, and runs
`generate "thecore_backend_commons:install"` at `:479`); every broadcaster of the ecosystem (this
gem's channels, model_driven_api, thecore_tcp_debug, thecore-tracker-tracks, thecore_ui_rails_admin).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-043 | host contract | confirmed | existing, not id-named: `test/generators/install_generator_test.rb` |
| BC-044 | host contract | confirmed | existing, not id-named: `test/channels/solid_cable_delivery_test.rb` |
| BC-045 | data integrity | confirmed | existing, not id-named: `test/channels/solid_cable_delivery_test.rb` |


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

**BC-045 Messages are kept one day.** Given the production config, then rows older than one day are
trimmed by Solid Cable's autotrim in the broadcasting process (no job, no schedule) and subscribers
see a message within about 0.1 s (read only for the trim).

## SMTP settings and tester

Mail delivery configured from ThecoreSettings `smtp` at send time.
`ThecoreBackendCommons::SmtpConfig` (`lib/thecore_backend_commons/smtp_config.rb`: `setting`,
`delivery_options`), the mailer concern `SmtpDeliverable` (`app/mailers/concerns/smtp_deliverable.rb`:
`configure_smtp_delivery`, `smtp_setting`), `ThecoreBackendCommons::SmtpTester`
(`lib/thecore_backend_commons/smtp_tester.rb`), the rake task `thecore_backend_commons:smtp:test`
(`lib/tasks/thecore_backend_commons_tasks.rake`) and the `smtp` seeds (`db/seeds.rb:4-13`). The
app-wide `delivery_method = :smtp` is in [Framework-imposed host config](#framework-imposed-host-config)
(BC-073).

Callers outside this gem: MyTask IMAS' `IntegrationLogMailer` and `PdfReportMailer` concern
(`include SmtpDeliverable`, `smtp_setting(:from)`; `ReportMailer`, `FreeReportMailer` through it),
`app/models/integration_log.rb:18` (reads `smtp.address` directly); mydeli-luxottica's
`EmployeeOtpMailer` (`include SmtpDeliverable`, `SmtpConfig.setting("from")`); mydeli_models'
`EmployeeMailer` (`SmtpConfig.delivery_options`, Odoo #7147, and `smtp.from` read directly) and its
seeds (`port 587`, `authentication "none"`, `enable_starttls_auto true`).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-046 | external integrations | confirmed | |
| BC-047 | external integrations | disputed: [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15) | |
| BC-048 | external integrations | disputed: [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15) | |
| BC-049 | external integrations | disputed: [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15) | |
| BC-050 | security | disputed: [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15) | |
| BC-051 | host contract | disputed: [#17](https://github.com/gabrieletassoni/thecore_backend_commons/issues/17) | |
| BC-052 | other | disputed: [#16](https://github.com/gabrieletassoni/thecore_backend_commons/issues/16) | |
| BC-053 | other | disputed: [#16](https://github.com/gabrieletassoni/thecore_backend_commons/issues/16) | |
| BC-054 | host contract | disputed: [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15) | |


**BC-046 Delivery options from the settings.** Given no `smtp` rows, when
`SmtpConfig.delivery_options`, then `{ port: 587, tls: false, enable_starttls_auto: true }`. Given
`address " smtp.example.com "`, `domain " example.com "`, then `address: "smtp.example.com"`,
`domain: "example.com"`: every string is stripped and a blank one dropped. The settings are read on
every call (no restart).

**BC-047 The port chooses the TLS mode.** *Today*: Given `smtp.port` `"465"`, then `tls: true,
enable_starttls_auto: false` (also with `enable_starttls_auto "true"`); `"587"`, `"25"`, `"2525"`
→ that port, `tls: false`; no row → 587; `""` (the seeded value) or `"abc"` → port `0`. *Intended* (maintainer, 2026-12-13, [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15)): blank or non-numeric → 587.

**BC-048 Credentials only with an authentication.** *Today*: Given `authentication` blank or `"none"`, then
no `authentication`, `user_name` or `password` key is returned even when set; `"plain"` →
`authentication: :plain` with `user_name` and `password`; `"LOGIN"` → `:LOGIN` (case kept). *Intended* (maintainer, 2026-12-13, [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15)): the authentication is downcased: `"LOGIN"` → `:login`.

**BC-049 STARTTLS switch.** *Today*: Given a non-465 port, then `enable_starttls_auto` is `false` for
`"false"`, `"False"`, `"f"`, `"0"`, `"no"` (case-insensitive, trimmed) and `true` for anything else
(`"off"`, `"n"`, `""`, no row). *Intended* (maintainer, 2026-12-13, [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15)): `"off"` and `"n"` also give `false`.

**BC-050 The password is trimmed.** *Today*: Given `password " p w "` and `authentication "plain"`, then
`password: "p w"`. *Intended* (maintainer, 2026-12-13, [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15)): the password is never stripped: `" p w "` stays `" p w "`.

**BC-051 Mailers that include SmtpDeliverable.** *Today*: Given a mailer with `include SmtpDeliverable`, when
it builds a mail and `smtp.address` is set (`"smtp.example.com"`, `port "2525"`), then the message's
delivery method is `Mail::SMTP` with `SmtpConfig.delivery_options` (`address: "smtp.example.com",
port: 2525`); with a blank address the message keeps the app's delivery method (`:smtp` in every
environment, BC-073). `smtp_setting(:from)` returns `smtp.from`'s raw value (nil when absent). *Intended* (maintainer, 2026-12-13, [#17](https://github.com/gabrieletassoni/thecore_backend_commons/issues/17)): with a blank address the message keeps the host's delivery method, which is `:smtp` only in production (BC-073) and the host's own (`:test` in test) elsewhere; `SmtpDeliverable`'s comment says so.

**BC-052 The SMTP tester.** *Today*: When `SmtpTester.call(recipient)`: with a blank recipient it uses
`mytask.default_email`; with neither it raises `ArgumentError` "No recipient given and
mytask.default_email is not configured."; with a blank `smtp.address` it raises `ArgumentError`
"smtp.address is not configured in ThecoreSettings."; otherwise it prints address, port, domain,
user name, authentication, TLS, STARTTLS and `from` (never the password), sends a mail from
`smtp.from` (or `"noreply@mytask.local"`) to the recipient with subject
`"[MyTask] SMTP test — <YYYY-MM-DD HH:MM:SS Z>"`, prints `OK: email delivered successfully.` and
returns `true`; a delivery error prints `ERROR: <Class>: <message>` (e.g.
`Errno::ECONNREFUSED: Connection refused - connect(2) for "127.0.0.1" port 9`) and returns `false`. *Intended* (maintainer, 2026-12-13, [#16](https://github.com/gabrieletassoni/thecore_backend_commons/issues/16)): the recipient is required (no `mytask.default_email` fallback; a missing one prints `ERROR: …` and returns `false`, BC-053); subject and body use `main.app_name` instead of MyTask; the sender is `smtp.from`, else `smtp.user_name`, else `noreply@localhost`.

**BC-053 The SMTP test task.** *Today*: When `bin/rails thecore_backend_commons:smtp:test[you@example.com]`
(or without the argument), then it runs the tester and exits with status 1 when it returns `false`;
an `ArgumentError` aborts the task (status 1, read only). *Intended* (maintainer, 2026-12-13, [#16](https://github.com/gabrieletassoni/thecore_backend_commons/issues/16)): a missing recipient or address prints `ERROR: <message>` and the tester returns `false`, so the task exits 1 without a stack trace.

**BC-054 SMTP keys are seeded blank.** *Today*: Given `db/seeds.rb` on a new installation, then the rows
`smtp.delivery_method`, `from`, `address`, `port`, `domain`, `user_name`, `password`,
`authentication`, `enable_starttls_auto` exist with `raw: ""` (thecore_auth_commons ≥ 3.14.0,
AUTH-014), and an existing value is never overwritten; `delivery_options` then answers
`{ port: 0, tls: false, enable_starttls_auto: true }`. `smtp.delivery_method` is read by nothing. *Intended* (maintainer, 2026-12-13, [#15](https://github.com/gabrieletassoni/thecore_backend_commons/issues/15)): `smtp.delivery_method` is no longer seeded (existing rows untouched); with the blank rows `delivery_options` answers `{ port: 587, tls: false, enable_starttls_auto: true }` (BC-047).

## Time zone aware attributes

The `time_zone_aware(*fields)` DSL and its module functions: `TimeZoneAware`
(`app/models/concerns/time_zone_aware.rb`: `time_zone_aware`, `server_time_zone`, `localize`,
`valid_zone?`, `validate_zone`). Declared here on `PushMessage`'s `sent_at`, `received_at`, `read_at`.

Callers outside this gem: mytask (`time_zone_aware` on `Task`, `Project`, `TimeTable`,
`FreeTimeTable`, `Report`, `FreeReport`, `Assignment`, `Milestone`, `Unavailability`; the module
functions in `app/lib/analytics_extract_csv.rb`, `app/lib/punch_clock_sql.rb`,
`app/models/analytics_extract.rb`, `lib/mytask.rb`, `db/seeds.rb`); MyTask IMAS (`lib/import/tasks.rb`,
`lib/import/unavailabilities.rb`, `config/initializers/push_subscriber_concern.rb`'s
`server_time_zone` action); model_driven_api (`config/initializers/time_with_zone.rb`,
`lib/model_driven_api/engine.rb`, which serialize the localized values).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-055 | host contract | confirmed | existing, not id-named: `test/models/push_message_test.rb` |
| BC-056 | data integrity | disputed: [#31](https://github.com/gabrieletassoni/thecore_backend_commons/issues/31) | existing, not id-named: `test/models/push_message_test.rb` |
| BC-057 | host contract | confirmed | existing, not id-named: `test/models/push_message_test.rb` |
| BC-058 | host contract | disputed: [#32](https://github.com/gabrieletassoni/thecore_backend_commons/issues/32) | |
| BC-059 | host contract | confirmed | |


**BC-055 Declaring a field.** Given a model with a UTC datetime column `sent_at` and a string
column `sent_at_time_zone`, when its class calls `time_zone_aware :sent_at`, then instances answer
`sent_at_server_tz` and `sent_at_record_tz`, a validation runs on `sent_at_time_zone`, and both
methods are merged into the class's `json_attrs[:methods]` (a `json_attrs` class attribute is
created when missing): `PushMessage.json_attrs[:methods]` ends with `:sent_at_server_tz,
:sent_at_record_tz, :received_at_server_tz, :received_at_record_tz, :read_at_server_tz, :read_at_record_tz`.

**BC-056 Which zones are valid.** *Today*: Given a `<field>_time_zone` of `nil`, `""`, `"Europe/Rome"`,
`"UTC"` or `"Rome"`, then the record is valid; `"+02:00"`, `"2"`, `"Mars/Base"` or `"bogus"` add
error `:invalid` on that attribute. *Intended* (maintainer, 2026-12-13, [#31](https://github.com/gabrieletassoni/thecore_backend_commons/issues/31)): only IANA identifiers (`TZInfo::Timezone` names) and blank are valid: `"Rome"` adds `:invalid`. Before the change, a read-only check of the stored `*_time_zone` and `main.time_zone` values on Labs decides a data migration to IANA names.

**BC-057 Localized values.** Given `sent_at` 2026-07-01 10:00 UTC: with `sent_at_time_zone
"America/New_York"`, `sent_at_record_tz` is `2026-07-01 06:00:00 -0400`, rendered in JSON as
`"2026-07-01T06:00:00.000-04:00"`; with a blank record zone it uses the server zone; with neither
(no `main.time_zone`) or an unknown zone it is the UTC value unchanged; `sent_at_server_tz` uses
only the server zone. A nil field gives `nil` for both.

**BC-058 The server zone.** *Today*: When `TimeZoneAware.server_time_zone`, then it returns
`Settings.ns(:main).time_zone` or `nil` when blank, as stored (an unknown name is returned as is and
`localize` leaves the value unshifted). The namespace is loaded once per process (thecore_settings):
a `main.time_zone` row created after the first read is not seen in that process. *Intended* (maintainer, 2026-12-13, [#32](https://github.com/gabrieletassoni/thecore_backend_commons/issues/32)): the `main.time_zone` row is read directly with a 60 s per-process cache, as `ActivityLog` does (forgotten at once in the process that saves a `main` setting): a new or changed value is seen within 60 s without a restart.

**BC-059 The module functions.** `TimeZoneAware.localize(value, zone_name)`: `nil` value → `nil`;
`"Europe/Rome"` → `2026-07-01 12:00:00 +0200` for 10:00 UTC; blank, `"+02:00"`, `"2"` or unknown
names → the value unchanged. `valid_zone?(value)`: blank → `true`, else whether
`ActiveSupport::TimeZone[value]` exists. A model declaring a field without its `_time_zone` column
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
`smart_merge` through `ModelDrivenApi.smart_merge` in about forty `Api::` concerns of mytask,
thecore_print_commons, corporate-printers, zpl_management, check-items, measure-units; mytask's seeds
(`append_assets`/`remove_assets` through `PATCH /api/v2/projects/:id`).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-060 | host contract | confirmed | existing, not id-named: `test/lib/thecore_backend_commons/default_module_registry_test.rb` |
| BC-061 | host contract | confirmed | existing, not id-named: `test/lib/thecore_backend_commons/default_module_registry_test.rb` |
| BC-062 | host contract | confirmed | existing, not id-named: `test/lib/thecore_backend_commons/default_module_registry_test.rb` |
| BC-063 | host contract | confirmed | existing, not id-named: `test/models/base_application_record_concern_registration_test.rb` |
| BC-064 | host contract | confirmed | existing, not id-named: `test/models/base_application_record_concern_registration_test.rb` |
| BC-065 | data integrity | confirmed | |
| BC-066 | data integrity | confirmed | |
| BC-067 | security | confirmed | |
| BC-068 | host contract | confirmed | existing, not id-named: `test/lib/smart_merge_test.rb` |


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
into the class named `User`. Classes defined before the hook get them at once, parents before
children; an anonymous class gets neither and raises nothing; re-running `to_prepare` adds nothing.

**BC-064 Default json_attrs methods.** Given a model with `BaseApplicationRecordConcern`, then its
`json_attrs` gets `methods: [:assets_paths, :rich_content_html]` merged into what is there: after
model_driven_api's `{ except: [] }` → `{ except: [], methods: [:assets_paths, :rich_content_html] }`;
a model's own concern in its class body merges on top. `User`, defined before the hook in the Dummy
app, has `{ methods: [:assets_paths, :rich_content_html] }`.

**BC-065 Rich content.** Given a model, then it has `has_rich_text :rich_content`, and
`rich_content_html` is `rich_content.body.to_html`, or `nil` without rich content (read only for
Action Text: stubbed in the Dummy app).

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
`config/initializers/add_to_db_migrations.rb`, the core extensions (`config/initializers/concern_integer.rb`,
`concern_string.rb`, `extension_nil.rb`, `extension_string.rb`, included by
`config/initializers/after_initialize.rb`), `config/initializers/abilities.rb`, the locales
(`config/locales/{en,it}.yml`, `{en,it}.devise.custom.yml`), the seed `main.app_name`
(`db/seeds.rb:1-2`) and the libraries `lib/thecore_backend_commons.rb` requires for everyone. The
production job adapter is thecore_background_jobs' (`test/initializers/job_handover_test.rb`).

Callers outside this gem: every host (the settings apply to all of them; their production files
leave `allowed_request_origins` commented out); thecore_auth_commons merges every `Abilities::*`
into the host's `Ability` (`config/initializers/concern_cancancan.rb:13`); MyTask IMAS'
`test/integration/pdf_custom_action_authorization_test.rb:74` relies on `delivery_method = :smtp`;
model_driven_api uses `HttpAcceptLanguage::AutoLocale` (`app/controllers/api/v2/application_controller.rb:3`)
without declaring `http_accept_language`; zpl_management uses `ULID.generate`
(`config/initializers/concern_endpoint_printer.rb:113`) and `active_storage_validations`' `attached:`
(`app/models/label_image.rb:8`) without declaring them; thecore_ui_commons ships the same
`tiered_times` locale keys. No caller of `to_tiered_times`, `likeize`, `to_bool`, `seed_dump`,
`ostruct` or `csv` through this gem was found (thecore_download_documents and mytask use `CSV` and
declare `csv` themselves).

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-069 | host contract | confirmed | |
| BC-070 | host contract | confirmed | existing, not id-named: `test/initializers/application_config_test.rb` |
| BC-071 | host contract | confirmed | |
| BC-072 | other | disputed: [#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14) | |
| BC-073 | host contract | disputed: [#17](https://github.com/gabrieletassoni/thecore_backend_commons/issues/17) | |
| BC-074 | security | disputed: [#21](https://github.com/gabrieletassoni/thecore_backend_commons/issues/21) | |
| BC-075 | host contract | disputed: [#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14) | |
| BC-076 | other | disputed: [#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14) | |
| BC-077 | other | confirmed | |
| BC-078 | security | confirmed | |
| BC-079 | host contract | disputed: [#33](https://github.com/gabrieletassoni/thecore_backend_commons/issues/33) | |
| BC-080 | other | confirmed | |


**BC-069 The app's sub-path.** Given `RAILS_RELATIVE_URL_ROOT` unset, then
`config.relative_url_root` is `"/"`; set, it is its value.

**BC-070 The asset prefix only with an asset pipeline.** Given a host whose `config` responds to
`assets` (Sprockets, as with RailsAdmin), then `config.assets.prefix` is
`"<RAILS_RELATIVE_URL_ROOT>/assets"` with `//` squeezed (`"/assets"` when unset); a host without an
asset pipeline boots and nothing is set.

**BC-071 Active Storage routes.** Given `RAILS_RELATIVE_URL_ROOT` unset, then
`config.active_storage.routes_prefix` is `""` and the blob routes are
`/blobs/redirect/:signed_id/*filename`, `/blobs/proxy/:signed_id/*filename` and
`/blobs/:signed_id/*filename`; set, the prefix is its value (read only).

**BC-072 A no-op storage line.** *Today*: Given `config.active_storage.configure :Disk, root: <app>/storage`,
then nothing is configured: the call returns `nil` and adds no key. *Intended* (maintainer, 2026-12-13, [#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14)): drop: the line is deleted and this entry with it.

**BC-073 Mail goes through SMTP everywhere.** *Today*: Given any environment, the test one included, then
`config.action_mailer.delivery_method` and `ActionMailer::Base.delivery_method` are `:smtp`
(this gem's initializer runs after the host's environment files). *Intended* (maintainer, 2026-12-13, [#17](https://github.com/gabrieletassoni/thecore_backend_commons/issues/17)): `:smtp` is imposed only in production; development and test keep the host's own delivery method.

**BC-074 WebSocket origins.** *Today*: Given `config.action_cable.allowed_request_origins` =
`[/http:\/\/*/, /https:\/\/*/, /file:\/\/*/, "file://", nil]`, then a handshake with Origin
`"https://evil.example"`, `"http://evil.example"`, `"file://"` or no Origin is accepted; `"null"`,
`"chrome-extension://abc"` and `"ws://x"` are refused. *Intended* (maintainer, 2026-12-13, [#21](https://github.com/gabrieletassoni/thecore_backend_commons/issues/21)): allowed origins come from `ACTION_CABLE_ALLOWED_ORIGINS` (comma-separated), defaulting to the app's own origin; no Origin (`nil`) and `file://` are always accepted; `"https://evil.example"` is refused unless listed.

**BC-075 Core extensions.** *Today*: Given the app has booted, then: `3661.to_tiered_times` →
`"1 Hour, 1 Minute, and 1 Second"` (Italian `"1 Ora, 1 Minuto e 1 Secondo"`),
`90061.to_tiered_times(true)` → `"1 Day, 1 Hour, and 1 Minute"`, `0.to_tiered_times` → `""`,
`59.to_tiered_times(true)` → `""`, `(-61).to_tiered_times` →
`"-1 Days, 23 Hours, 58 Minutes, and 59 Seconds"`; `" foo-bar  baz! àè ".likeize` → `"foo%bar%baz"`;
`"true"`, `"TRUE"`, `"True"`.to_bool → `true`, `"yes"`, `"1"`, `"t"`, `"false"` → `false`;
`nil.to_bool` and `NilClass.to_bool` → `false`; `true` and `1` do not respond to `to_bool`. *Intended* (maintainer, 2026-12-13, [#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14)): drop: the four extension files and the `tiered_times` locale keys are deleted (thecore_ui_commons keeps its own), and this entry with them.

**BC-076 An empty ability.** *Today*: Given thecore_auth_commons' `Ability`, then
`Abilities::ThecoreBackendCommons.new(user)` adds no rule for `nil`, a user or an admin; a signed-in
object without `admin?` raises `NoMethodError`. *Intended* (maintainer, 2026-12-13, [#14](https://github.com/gabrieletassoni/thecore_backend_commons/issues/14)): drop: `Abilities::ThecoreBackendCommons` is deleted and this entry with it.

**BC-077 Login failures do not tell which part was wrong.** Given Devise's messages, then
`devise.failure.user.invalid` and `devise.failure.user.not_found_in_database` are both
`"Invalid credentials or password."` (en) and `"Credenziali di accesso errate."` (it); the files also
set the password-changed mail, the sign-out link and the minimum-length strings in both languages.

**BC-078 The engine's migrations run in place.** Given a host, then this gem's `db/migrate` is
appended to `config.paths["db/migrate"]`: `bin/rails db:migrate` runs the push and Solid Cable
migrations from the gem without copying them; their versions are unique across the host
(`20260908000010` placed past mytask's `2026090800000{1..9}`).

**BC-079 Libraries every host gets.** *Today*: Given a host bundling this gem, then `WebPush`, `SolidCable`,
`Roo`, `CSV`, `ULID`, `SeedDump`, `HttpAcceptLanguage`, `ActiveStorageValidations`, `OpenStruct`,
`deep_merge` (Rails compat), `rails-i18n` and `devise-i18n` are loaded (`defined?` is `"constant"`
for each) without the host declaring them. *Intended* (maintainer, 2026-12-13, [#33](https://github.com/gabrieletassoni/thecore_backend_commons/issues/33)): once model_driven_api ([model_driven_api#14](https://github.com/gabrieletassoni/model_driven_api/issues/14): `http_accept_language`) and zpl_management ([Odoo 7149](https://odoo.labs.bancolini.com/odoo/project.task/7149): `ulid`, `ostruct`, `active_storage_validations`) declare what they use, this gem stops bringing `ostruct`, `csv`, `ulid`, `seed_dump`, `http_accept_language` and `active_storage_validations` (`roo`: BC-084); `rails-i18n` and `devise-i18n` stay.

**BC-080 The application name seed.** Given `db/seeds.rb` on a new installation, then
`main.app_name` is `"The Core by Gabriele Tassoni"`; an existing value is kept.

## Spreadsheet import

Reading uploaded spreadsheets with roo, which this gem brings (`require "roo"` in
`lib/thecore_backend_commons.rb`, `roo ~> 3.0` in the gemspec). `.xls` was dropped in 3.18.0 with
`roo-xls` (its `spreadsheet` gem is GPL-3.0, #9).

Callers outside this gem: thecore-spot-items-importer (`lib/thecore_spot_items_importer.rb:79`,
`Roo::Spreadsheet.open(file)`), which since Odoo 6502 declares `roo ~> 3.0` in its own gemspec and
requires it itself.

| id | risk | status | test |
| --- | --- | --- | --- |
| BC-081 | host contract | disputed: [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34) | existing, not id-named: `test/lib/spreadsheet_import_test.rb` |
| BC-082 | host contract | disputed: [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34) | existing, not id-named: `test/lib/spreadsheet_import_test.rb` |
| BC-083 | host contract | disputed: [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34) | existing, not id-named: `test/lib/spreadsheet_import_test.rb` |
| BC-084 | security | disputed: [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34) | existing, not id-named: `test/gemspec_test.rb` |


**BC-081 Reading an .xlsx.** *Today*: Given an `.xlsx` with rows `code,name` / `A1,Bolt` / `B2,Nut`, when
`Roo::Spreadsheet.open(path).sheet(0).parse(headers: true, clean: true)`, then
`[{"code"=>"code","name"=>"name"}, {"code"=>"A1","name"=>"Bolt"}, {"code"=>"B2","name"=>"Nut"}]`
(the header row comes back first). *Intended* (maintainer, 2026-12-13, [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34)): drop: roo leaves this gem, the seam is deleted, ids not reused.

**BC-082 Reading a .csv.** *Today*: Given `"code,name\nA1,Bolt\nB2,Nut\n"` in a `.csv`, when parsed the same
way, then the same three hashes. *Intended* (maintainer, 2026-12-13, [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34)): drop: roo leaves this gem, the seam is deleted, ids not reused.

**BC-083 An .xls is refused.** *Today*: Given an `.xls` file, when opened, then `ArgumentError` matching
`/Can't detect the type of/`. *Intended* (maintainer, 2026-12-13, [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34)): drop: roo leaves this gem, the seam is deleted, ids not reused.

**BC-084 No GPL spreadsheet reader.** *Today*: Given the gemspec, then `roo` is a runtime dependency and
neither `roo-xls` nor `spreadsheet` is. *Intended* (maintainer, 2026-12-13, [#34](https://github.com/gabrieletassoni/thecore_backend_commons/issues/34)): neither `roo`, `roo-xls` nor `spreadsheet` is a dependency (the check stays in `test/gemspec_test.rb`); the entry moves to Framework-imposed host config when this seam is deleted.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_backend_commons#12, 2026-12-06) per thecore ADR 0014, extended by the full
draft of 2026-12-13.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `config/initializers/concern_cable_connection.rb` `defined?(::JsonWebToken)` (model_driven_api), until 3.16 | WebSocket connection authentication | B | replaced by the JWT decoder extension point `ThecoreBackendCommons.jwt_decoder` (`lib/thecore_backend_commons/jwt_decoder.rb`, default HS256 verify); default and registered decoder tested here (BC-012, BC-014); model_driven_api registers its `JsonWebToken.decode` in its Phase A (model_driven_api#9), released and taken by the hosts as a pair |
| `config/initializers/concern_cable_connection.rb:29` `User.column_names.include?("encrypted_access_token")` | WebSocket connection authentication | C | host contract: the m2m token column (thecore-spot-overrides' migration, bcrypt digest); the Dummy app's `users` has none, the connection test adds it; present and absent cases (BC-008, BC-010) |
| `config/initializers/application_config.rb:5` `Rails.application.config.respond_to?(:assets)` | Framework-imposed host config | C | host contract: the host's asset pipeline (Sprockets for RailsAdmin, or none), no asset gem declared (thecore_generators#30); present and absent cases tested in `test/initializers/application_config_test.rb` (BC-070) |
| `config/initializers/after_initialize.rb:5` `ApplicationCable::Connection` (unguarded: the host must define it) | WebSocket connection authentication | C | host contract: the host's `ApplicationCable::Connection`, into which `CableConnectionConcern` is included (BC-001); the Dummy app's `test/dummy/app/channels/application_cable/connection.rb`; kept a host contract (maintainer, 2026-12-13), thecore_generators writes both files |
| `app/channels/activity_log_channel.rb:4`, `app/channels/push_notification_channel.rb:1` `ApplicationCable::Channel` (unguarded superclass) | Record-change messages, Web Push | C | host contract: the host's `ApplicationCable::Channel` (thecore_generators writes it); the Dummy app's `test/dummy/app/channels/application_cable/channel.rb` |
| `config/initializers/default_module_registry.rb:8` `install!(ApplicationRecord)`, `lib/thecore_backend_commons/engine.rb:25` `ApplicationRecord.descendants`; `app/models/push_*.rb` `< ApplicationRecord` (unguarded) | Default modules and base record concern | C | host contract: the host's `ApplicationRecord` (`primary_abstract_class`); the Dummy app's `test/dummy/app/models/application_record.rb` |
| `config.assets` stub in `test/dummy/config/application.rb` | (thecore_background_jobs' jobs monitor) | C | host contract: the host's asset pipeline, which Mission Control - Jobs configures unguarded at boot; settled by thecore_background_jobs (BGJ-010, every host has Sprockets through thecore_ui_rails_admin) |
| `has_rich_text` stub in `test/dummy/config/application.rb` (`ActiveSupport.on_load(:active_record)`, `unless respond_to?(:has_rich_text)`) | Default modules and base record concern | — | not an integration (Action Text is Rails), a test stub: removed by [#41](https://github.com/gabrieletassoni/thecore_backend_commons/issues/41) (maintainer, 2026-12-13: load Action Text in the Dummy app and test BC-065 for real) |
| `test/dummy/app/models/user.rb` (the Dummy app's own `User`, shadowing thecore_auth_commons') | WebSocket connection authentication, Web Push | — | not a guard: thecore_auth_commons is in the closure; removed by [#35](https://github.com/gabrieletassoni/thecore_backend_commons/issues/35) (maintainer, 2026-12-13): the Dummy app uses thecore_auth_commons' real `User`, its tables built by the engines' own migrations (`test/test_helper.rb`, no `schema.rb`), with a host-style Devise initializer (`test/dummy/config/initializers/devise.rb`, kind C) |

Not integrations: `TimeZoneAware`'s `respond_to?(:json_attrs)` (a class attribute this gem's own
`BaseApplicationRecordConcern` also defines); `CableConnectionConcern`'s `env["warden"]&.user` and
`catch(:warden)` (Warden and Devise come through thecore_auth_commons); the constants of the
dependency closure named unguarded (`ThecoreSettings::Setting`, `::Settings`, `Thecore::Seed` in
`db/seeds.rb`, `CanCan::Ability`, `User`, `BCrypt`, `JWT`, `WebPush`, `Mail`, `Roo`,
`ThecoreBackgroundJobs`). The Dummy app's Gemfile adds only `pg`, `minitest` and
`minitest-reporters`: no shipped code needs a gem missing from the gemspec. Declared but unused by
this gem's code: `ostruct`, `csv`, `ulid`, `seed_dump`, `http_accept_language`,
`active_storage_validations` (BC-079, dropped by [#33](https://github.com/gabrieletassoni/thecore_backend_commons/issues/33)). No dead branch
(kind D) was found.
