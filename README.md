This is part of [Thecore framework](https://github.com/gabrieletassoni/thecore/tree/release/3).

---

## Real-time messages (Action Cable): guide for frontend developers

**[docs/frontend/action-cable.md](docs/frontend/action-cable.md)** is the contract for frontends: how
to connect to `/cable` with the JWT, `PushNotificationChannel`, `ActivityLogChannel` and the shape of
each message.

Record-change messages (`ActivityLogChannel`, the `messages` room) are **off by default** since
3.13.0: an installation turns them on with the setting `action_cable.broadcast_record_changes` =
`true` (RailsAdmin → Settings). When on, a message says which record changed (`class`, `id`,
`action`) and whether it succeeded, never the record's data: clients read the data through the REST
API.

Action Cable runs on **Solid Cable** in the app's own database (no Redis): the host's
`config/cable.yml` is written by `bin/rails generate thecore_backend_commons:install` and the table
comes with `bin/rails db:migrate`. Details: `docs/agents/action-cable.md`.

**Allowed origins** (since 3.20.0, nothing to configure): the WebSocket accepts the backend's own
origin (also the one Rails sees behind a reverse proxy, from `X-Forwarded-Proto`/`X-Forwarded-Host`),
since 3.21.0 every sibling subdomain of the backend's host on the same scheme (backend
`api.example.com` → `https://planner.example.com`, `https://maintainer.example.com`; not for an IP
address or a single-label host), the origins of `FRONTEND_URL` (one URL or a comma-separated list;
`https://app.example.com/login` gives `https://app.example.com`),
the local frontend dev servers (`http://localhost:5173`, `:3000`, `:8080` and the `127.0.0.1`
equivalents), no `Origin` and `file://`. `ACTION_CABLE_ALLOWED_ORIGINS` (comma-separated) only adds
extra frontends on another domain, e.g. `https://app.other-domain.com`. A blank or
invalid `FRONTEND_URL` logs a warning at boot. Any other origin is refused (`Request origin not
allowed` in the log).

---

## Web Push notifications (VAPID)

Self-contained browser push notifications — no Firebase, no APNs, no third-party account required. The gem provides the server-side half: models, dispatch service, and ActionCable channel. The client integration guide (React + service worker) lives in the [`model_driven_api` README](../model_driven_api/README.md#web-push-vapid-from-a-react-client).

### How it works

```
Browser                   Rails backend
  │                            │
  │── POST subscribe ─────────►│  PushSubscriber.subscribe_for(user, endpoint:, p256dh:, auth:)
  │                            │
  │◄─ ActionCable stream ──────│  PushNotificationChannel streams push_notifications_subscriber_N
  │                            │
  │  [backend sends push]      │  PushNotificationService.dispatch(subscriber, message)
  │◄─ Web Push payload ────────│    → WebPush.payload_send (VAPID)
  │                            │    → message.sent_at = now
  │── POST acknowledge ────────►│  message.update!(received_at: / read_at:)
```

### Server configuration

VAPID keys are generated automatically the first time `rails db:seed` runs (and again, as a new pair, whenever `vapid.public_key` is blank: every browser must then subscribe again). You only need to set the contact email via RailsAdmin → Settings:

| ThecoreSettings key (`ns: :vapid`) | Purpose | Default |
|------------------------------------|---------|---------|
| `public_key` | VAPID public key (base64url) — send to browsers | generated at seed |
| `private_key` | VAPID private key — never expose to clients | generated at seed |
| `contact_email` | `mailto:` URI in VAPID `sub` claim (blank: `smtp.from`, else `admin@example.com`) | `""` (set this) |
| `max_messages_per_subscriber` | PushMessage retention cap per subscriber (blank, non-numeric or below 1: 500) | `"500"` |

> **Regenerating VAPID keys invalidates all existing `PushSubscriber` records.** Every registered browser must re-subscribe.

### Models

#### `PushSubscriber`

Represents one browser/device subscription registered by a `User`.

| Column | Type | Notes |
|--------|------|-------|
| `user_id` | bigint | FK to users |
| `endpoint` | text | Unique; push service URL provided by the browser |
| `p256dh` | string | ECDH public key (base64url) |
| `auth` | string | Auth secret (base64url) |
| `user_agent` | string | Browser/OS identifier |
| `expired_at` | datetime | `nil` = active; set when the push service returns 410 |

```ruby
# Upsert by endpoint (re-registering an existing browser updates the record)
PushSubscriber.subscribe_for(user, endpoint:, p256dh:, auth:, user_agent:)

# Scope: only active (not expired)
PushSubscriber.active

# Expire a subscriber (called automatically on 410 from push service)
subscriber.expire!
```

#### `PushMessage`

Records a notification payload and its lifecycle.

| Column | Type | Notes |
|--------|------|-------|
| `push_subscriber_id` | bigint | FK |
| `title` | string | Required |
| `body` | text | Required |
| `url` | string | URL to open on notification click (optional) |
| `icon` | string | Notification icon URL (optional) |
| `sent_at` | datetime | Populated by `PushNotificationService` on successful dispatch |
| `received_at` | datetime | Set by client via `acknowledge` endpoint |
| `read_at` | datetime | Set by client via `acknowledge` endpoint |

Old messages beyond `vapid.max_messages_per_subscriber` are pruned automatically after each dispatch (oldest first).

### `PushNotificationService`

```ruby
ThecoreBackendCommons::PushNotificationService.dispatch(subscriber, message)
```

1. Skips an expired subscriber (nothing is sent).
2. Calls `WebPush.payload_send` with the subscriber's keys and the VAPID credentials from `ThecoreSettings`.
3. On success: sets `message.sent_at = Time.current`.
4. On `WebPush::ExpiredSubscription` or `WebPush::InvalidSubscription` (HTTP 410/404 from push service): calls `subscriber.expire!`.
5. Prunes oldest `PushMessage` records if the subscriber exceeds the retention cap.
6. Sends the same payload on the subscriber's `PushNotificationChannel` stream, delivered or not.
7. Always returns `message` — errors are rescued and logged, never propagated. `PushDispatchJob`
   (the queued path) raises `PushDispatchJob::NotDelivered` when the message is still unsent and the
   subscriber not expired, so the failure shows in the jobs monitor.

### `PushNotificationChannel` (ActionCable)

```ruby
# In your connection.rb — current_user must be set
class ApplicationCable::Connection < ActionCable::Connection::Base
  identified_by :current_user
  # ... authenticate and set current_user
end
```

Subscribe from the frontend:

```javascript
// Stream for one subscriber (most common)
consumer.subscriptions.create(
  { channel: "PushNotificationChannel", subscriber_id: subscriberId },
  { received(data) { /* handle message */ } }
);

// Stream for all active subscribers of the current user
consumer.subscriptions.create(
  { channel: "PushNotificationChannel", user_id: currentUserId },
  { received(data) { /* handle message */ } }
);
```

The channel only streams to `subscriber_id` values that belong to `current_user` — unauthorized subscriber IDs are silently ignored.

`PushNotificationService.dispatch` also sends the Web Push payload (`id, title, body, sent_at, type,
url, icon`) on the subscriber's stream after every push attempt, through:

```ruby
PushNotificationChannel.broadcast_message(subscriber, payload)
# Sends payload to "push_notifications_subscriber_#{subscriber.id}"
```

---

## `DefaultModuleRegistry` — shared `ApplicationRecord.inherited` hook

Other gems in the ecosystem (`model_driven_api`, `thecore_ui_rails_admin`, ...) need to give
*every* model some default behavior — a default API serialization shape, a default RailsAdmin
navigation entry — without requiring a generated per-model concern file for the
no-customization case. Rather than each gem independently overriding
`ApplicationRecord.inherited` (and risking one override clobbering another), they all register
into this one shared registry:

```ruby
ThecoreBackendCommons::DefaultModuleRegistry.register(
  MyDefaultModule, # normally an ActiveSupport::Concern with an `included do ... end` block
  applies_to: ->(klass) { true } # optional; defaults to every ApplicationRecord subclass
)
```

Every registered module is `include`d, in registration order, into every `ApplicationRecord`
subclass for which `applies_to` returns true — at the moment the subclass is *defined*, not via
a post-boot scan (which would miss classes not yet autoloaded in development). This is wired up
by installing an `ApplicationRecord.inherited` hook from `config.to_prepare` (see
`config/initializers/default_module_registry.rb`), so it's already in place before Rails eager
loads every model in production.

Consumers today: `model_driven_api`'s `ModelDrivenApiDefaultJsonAttrs` (default `json_attrs`)
and `thecore_ui_rails_admin`'s `ThecoreUiRailsAdminDefaultNavigationConcern` (default
`navigation_label`/`navigation_icon`) — see their own READMEs for what each one does — and,
since 3.14.0, this gem's own `BaseApplicationRecordConcern` (every model) and
`ThecoreBackendCommonsUserConcern` (`User`), registered after the other gems' defaults. A model
that still needs custom behavior keeps (or adds) an explicit `Api::ModelName`/
`RailsAdmin::ModelName` concern exactly as before; it simply runs *after* the default and
overrides it. Full mechanics (idempotency, abstract/STI exclusion, `to_prepare` vs
`after_initialize` timing) are documented in this gem's `docs/agents/default-module-registry.md`.

---

## Background jobs

Every app using this gem runs its background jobs as `thecore_background_jobs` (`~> 3.1`, a
dependency of this gem) sets them up: Solid Queue in production, no retries by default
(`THECORE_JOB_RETRIES`, `THECORE_FAILED_JOBS_KEPT`), one log line per failed job without its
arguments, and `ThecoreBackgroundJobs.on_job_failure(handler)` to record failures elsewhere too.
See that gem's README. Until 3.14 this gem configured Sidekiq for it
(`docs/adr/0001-active-job-queue-adapter-is-framework-imposed.md`,
`docs/adr/0002-no-job-retries-failures-logged.md`, both amended by thecore ADR 0017).

---

## Invio email e configurazione SMTP

### Configurazione

Le impostazioni SMTP sono salvate in `ThecoreSettings` (namespace `:smtp`) e vengono caricate automaticamente dai seeds del gem:

| Chiave              | Descrizione                                                                 |
| ------------------- | --------------------------------------------------------------------------- |
| `address`           | Indirizzo del server SMTP (obbligatorio per abilitare la consegna)          |
| `port`              | Porta (vuota o non numerica: `587`); impostare `465` per SMTPS (SSL implicito) |
| `domain`            | Dominio HELO                                                                |
| `user_name`         | Username per l'autenticazione                                               |
| `password`          | Password per l'autenticazione (usata così com'è: gli spazi non vengono tolti) |
| `authentication`    | `plain`, `login`, `cram_md5` (maiuscole o minuscole), oppure `none`/vuoto per disabilitare l'auth |
| `enable_starttls_auto` | Impostare a `false`, `f`, `0`, `no`, `off` o `n` per disabilitare STARTTLS. Ignorato se `port` è `465` (SMTPS usa TLS implicito). |
| `from`              | Indirizzo mittente                                                          |

**Nota porta 465 (SMTPS):** la connessione viene wrappata in SSL dal primo byte. Impostare `enable_starttls_auto` a `false` non è sufficiente: occorre usare la porta `465` affinché `SmtpConfig` abiliti automaticamente `tls: true`. Le due modalità (SMTPS e STARTTLS) sono mutuamente esclusive — mescolarle causa un `Net::ReadTimeout`.

### Usare SmtpDeliverable nei mailer

Includere il concern `SmtpDeliverable` in qualsiasi `ActionMailer::Base` per leggere le impostazioni SMTP da `ThecoreSettings` al momento dell'invio (nessun riavvio necessario quando le impostazioni cambiano):

```ruby
class MyMailer < ApplicationMailer
  include SmtpDeliverable

  def my_email
    mail(
      from: smtp_setting(:from),
      to: "recipient@example.com",
      subject: "Hello"
    )
  end
end
```

Il concern registra automaticamente un `after_action :configure_smtp_delivery` che sovrascrive il delivery method con le impostazioni lette da `ThecoreSettings`. Se `smtp.address` è vuoto, il mailer usa il delivery method configurato nell'ambiente Rails (es. `:test` o `:letter_opener` in sviluppo).

Il metodo helper `smtp_setting(key)` è disponibile in tutta la classe mailer.

### Usare SmtpConfig direttamente

`ThecoreBackendCommons::SmtpConfig` è un modulo Ruby puro utilizzabile anche al di fuori dei mailer (es. script, job, rake task):

```ruby
opts = ThecoreBackendCommons::SmtpConfig.delivery_options
# => { address: "smtp.example.com", port: 465, tls: true, ... }

ThecoreBackendCommons::SmtpConfig.setting(:from)
# => "noreply@example.com"
```

### Testare la configurazione SMTP

Il gem espone `ThecoreBackendCommons::SmtpTester` e un rake task, disponibili automaticamente in qualsiasi app che include questo gem.

**Da rake task (shell):**

```bash
rails thecore_backend_commons:smtp:test[destinatario@example.com]
```

**Da Rails console:**

```ruby
ThecoreBackendCommons::SmtpTester.call("destinatario@example.com")
```

Il destinatario è obbligatorio (dal 3.19.0 non c'è più il ripiego su `mytask.default_email`). Il mittente è `smtp.from`, altrimenti `smtp.user_name`, altrimenti `noreply@localhost`; oggetto e testo riportano `main.app_name`.

Lo tester stampa i parametri SMTP effettivamente usati (inclusi `tls` e `enable_starttls_auto`) prima di tentare la consegna. Restituisce `true`/`false` dal console e exit code `1` dal rake task in caso di errore: ogni problema (destinatario mancante, `smtp.address` vuoto, errore di consegna) è stampato come `ERROR: …`, senza stack trace.
