# Web Push

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (PushSubscriber/PushMessage models, PushNotificationChannel, PushDispatchJob, PushNotificationService, VAPID settings, migrations). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Models

**`PushSubscriber`** (`app/models/push_subscriber.rb`):
Represents a browser/device subscription registered by a `User` for receiving Web Push notifications via VAPID.

Fields: `user_id` (FK), `endpoint` (unique, text), `p256dh`, `auth`, `user_agent`, `expired_at` (datetime, null = active).

Key interface:
- `PushSubscriber.active` — scope, returns only records with `expired_at IS NULL`
- `PushSubscriber.subscribe_for(user, endpoint:, p256dh:, auth:, user_agent:)` — upsert by endpoint; resets `expired_at` if subscriber was expired
- `subscriber.expire!` — sets `expired_at = Time.current`
- `subscriber.push_messages` — `has_many :push_messages, dependent: :destroy`

API serialization (`json_attrs`) and RailsAdmin configuration are applied from external gems: `model_driven_api` registers `json_attrs` with user data; `thecore_ui_rails_admin` registers rails_admin config. The model itself has no direct dependency on these gems.

**`PushMessage`** (`app/models/push_message.rb`):
Records a push notification payload tied to a `PushSubscriber`. Created before dispatch; `sent_at` is populated after successful delivery.

Fields: `push_subscriber_id` (FK), `title` (string, required), `body` (text, required), `url` (string, optional), `icon` (string, optional), `sent_at` (datetime), `received_at` (datetime), `read_at` (datetime), `sender_user_id` (a `users` id without constraint, optional — null for system-generated notifications, and set to null when the sender is destroyed: `User#sent_push_messages` is `dependent: :nullify` since 3.19.0, #28), `message_type` (string, default `"communication"` — `"communication"` for general notifications, `"message"` for direct user messages). Declares `sent_at`/`received_at`/`read_at` through `TimeZoneAware` (see `docs/agents/time-zone-aware.md`), gaining `sent_at_time_zone`/`received_at_time_zone`/`read_at_time_zone` columns.

Associations: `belongs_to :sender, class_name: "User", foreign_key: :sender_user_id, optional: true`. Note: `sender_user_id` identifies the *human sender*; `user_id` in `push_subscribers` identifies the *recipient* — do not confuse the two.

Validations: `title` and `body` presence required.

API serialization (`json_attrs`) and RailsAdmin configuration are applied from external gems following the Thecore ATOM isolation principle (see `docs/agents/atom-isolation.md`).

## PushNotificationChannel

**`PushNotificationChannel`** (`app/channels/push_notification_channel.rb`):
ActionCable channel for delivering push notifications in real-time to connected browser clients.

Two subscription modes:
- `params[:subscriber_id]` — streams from a single subscriber's room (only if it belongs to `current_user`)
- `params[:user_id]` — streams from all active subscribers of that user (only if `params[:user_id].to_s == current_user.id.to_s`; before 3.19.0 `to_i`, so `"<id>abc"` matched)

Stream room name: `"push_notifications_subscriber_#{subscriber.id}"`

Class methods: `PushNotificationChannel.stream_name(subscriber)` and `PushNotificationChannel.broadcast_message(subscriber, payload)`, which `PushNotificationService.dispatch` calls after every Web Push attempt (sent, failed or expired) with the Web Push payload (`id, title, body, sent_at, type, url, icon`, nil keys dropped): the in-app copy of the push (BC-040, since 3.19.0, #25). Action Cable's own `broadcast_to` is no longer overridden (before 3.19.0 it sent `message.as_json` and nobody called it).

## Jobs

**`PushDispatchJob`** (`app/jobs/push_dispatch_job.rb`):
ActiveJob job that dispatches a single `PushMessage` via `PushNotificationService`. Enqueued by `Endpoints::PushSubscriber#send_push` (bulk path) — one job per subscriber.

- Queue: `ThecoreBackgroundJobs.queue_name(:default)`, i.e. `"<COMPOSE_PROJECT_NAME>_default"` (`"notset_default"` without it): the queue the Solid Queue worker polls (BC-038).
- Raises `PushDispatchJob::NotDelivered` when the message is still unsent and the subscriber not expired after `dispatch` (BC-035).
- `perform(push_message_id)` — loads the `PushMessage` by id (returns early if not found), then calls `ThecoreBackendCommons::PushNotificationService.dispatch(subscriber, message)`.

## PushNotificationService

**`ThecoreBackendCommons::PushNotificationService`** — sends a Web Push notification to a subscriber and records the result on the `PushMessage`.

Key interface:
- `PushNotificationService.dispatch(subscriber, message)` — class-level entry point; sends the push, updates `message.sent_at` on success, calls `subscriber.expire!` on `WebPush::ExpiredSubscription` or `WebPush::InvalidSubscription`, prunes oldest messages if count exceeds `vapid.max_messages_per_subscriber` limit, and always returns `message`. An already expired subscriber is skipped: no Web Push is attempted (since 3.19.0, #29). Other errors are rescued and logged; they do not propagate from `dispatch`, but `PushDispatchJob` raises `PushDispatchJob::NotDelivered` when the message is still unsent and the subscriber not expired, so the job failure is recorded by thecore_background_jobs (jobs monitor, `THECORE_JOB_RETRIES`).
- VAPID keys are read from `ThecoreSettings` (ns `:vapid`, keys `public_key`, `private_key`, `contact_email`) at dispatch time.
- Push payload includes: `id` (PushMessage PK), `title`, `body`, `sent_at` (ISO 8601, from `created_at`), `type` (from `message_type`, default `"communication"`), `url`, `icon` (nil fields removed via `compact`).

## VAPID (ns: `:vapid`)
| Key | Purpose | Default |
|-----|---------|---------|
| `public_key` | VAPID public key (base64url) | generated at seed |
| `private_key` | VAPID private key (base64url) | generated at seed |
| `contact_email` | Contact email for VAPID `sub` claim; blank → `smtp.from`, else `admin@example.com` (3.19.0) | `""` |
| `max_messages_per_subscriber` | PushMessage retention limit per subscriber; blank, non-numeric or below 1 → 500 (3.19.0; before it, 0: every message deleted) | `"500"` |

Keys are generated automatically at `db:seed` when `vapid.public_key` is blank: both keys of the new pair are written directly, overwriting a leftover private key (since 3.19.0, #26; before it `save_setting` kept the old private key next to the new public one), and the seed prints that every browser must subscribe again. **Regenerating keys invalidates all existing PushSubscribers** — browsers must re-subscribe.

## Migrations

- `20260616000001_create_push_subscribers` — creates `push_subscribers` table with unique index on `endpoint`
- `20260616000002_create_push_messages` — creates `push_messages` table (`push_subscriber_id` indexed, no constraint until `20261213000001`)
- `20260625000001_add_sender_user_id_to_push_messages` — adds optional, indexed `sender_user_id` (a `users` id, no constraint) to `push_messages`
- `20260629000001_add_message_type_to_push_messages` — adds `message_type` string column (not null, default `"communication"`) to `push_messages`
- `20260908000010_add_time_zone_columns_to_push_messages` — adds `sent_at_time_zone`/`received_at_time_zone`/`read_at_time_zone` string columns to `push_messages` (version deliberately picked past `mytask`'s own `2026090800000{1..9}` range — engine migration versions share one `schema_migrations` table across the whole host app, so they must be globally unique, not just unique within this gem)
- `20261213000001_add_push_subscriber_foreign_key_to_push_messages` — deletes orphan `push_messages` (no subscriber), then adds the foreign key `push_messages.push_subscriber_id → push_subscribers` `ON DELETE CASCADE` (3.19.0, #28)
