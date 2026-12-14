# Action Cable for frontend developers

What a frontend talking to a Thecore backend (any app built on `thecore_backend_commons`) needs to
know to use real-time messages: how to connect, which channels exist, what each one sends and what
changed in 3.13.0.

Backend-side details (authentication internals, tests) are in `docs/agents/action-cable.md` and
`docs/agents/web-push.md`.

## Contents

- [Connecting](#connecting)
- [Channels at a glance](#channels-at-a-glance)
- [PushNotificationChannel](#pushnotificationchannel)
- [ActivityLogChannel (record changes)](#activitylogchannel-record-changes)
- [What changed in 3.13.0](#what-changed-in-3130)
- [Checklist](#checklist)

## Connecting

One WebSocket per browser tab, at `/cable` on the backend's host, with the user's JWT in the query
string (browsers cannot set an `Authorization` header on a WebSocket):

```javascript
import { createConsumer } from "@rails/actioncable";

const consumer = createConsumer(`wss://${backendHost}/cable?token=${encodeURIComponent(jwt)}`);
```

- Use the **current** JWT, the one the REST API last returned. The signature and the expiry are
  checked: an expired, forged or unsigned token is refused, and so is a locked user.
- The backend checks the user **when the connection opens**, and closes the connections of a user
  an administrator locks (since 3.19.0): the client then reconnects and is refused. Each time you reconnect (network
  drop, server restart, token renewal), build the URL again with the latest JWT: a consumer created
  with an old token keeps retrying with it and is refused every time.
- After logout, `consumer.disconnect()`.
- The page's origin must be allowed. Since 3.20.0 nothing needs asking for the usual cases: the
  frontend at the backend's `FRONTEND_URL`, the local dev servers (`http://localhost:5173`,
  `:3000`, `:8080`, also on `127.0.0.1`) and, since 3.21.0, any frontend on a sibling subdomain of
  the backend on the same scheme (backend `api.example.com` → `https://planner.example.com`) are
  accepted. A frontend on another domain must be in the backend's `FRONTEND_URL` or
  `ACTION_CABLE_ALLOWED_ORIGINS` (comma-separated, e.g. `https://app.other.com`); otherwise the handshake is refused and the backend logs
  `Request origin not allowed: <origin>`.
- Behind a reverse proxy, `/cable` must forward the WebSocket upgrade headers (`Upgrade: websocket`,
  `Connection: upgrade`). Without them the backend logs `Failed to upgrade to WebSocket` and the
  client keeps reconnecting: that is a proxy problem, not a frontend one.

## Channels at a glance

| Channel | Always available | Who receives what | Typical use |
| --- | --- | --- | --- |
| `PushNotificationChannel` | yes | only the connected user, only their own push messages | in-app notifications next to Web Push |
| `ActivityLogChannel` | **no**: off unless the installation turns it on | every connected user receives *that* a record changed (class, id, action), never its data | refreshing a list or a view when data changes |

## PushNotificationChannel

Subscribe with the user's id (all of the user's active push subscriptions) or with one push
subscriber id:

```javascript
consumer.subscriptions.create(
  { channel: "PushNotificationChannel", user_id: currentUserId },
  { received(message) { /* show it */ } }
);

// or, for one registered browser/device
consumer.subscriptions.create(
  { channel: "PushNotificationChannel", subscriber_id: subscriberId },
  { received(message) { /* show it */ } }
);
```

- A `user_id` that is not the connected user's, or a `subscriber_id` that is not theirs or is
  expired, streams nothing (no error: the subscription is confirmed but silent).
- `message` is the same payload the browser receives via Web Push, sent after every push attempt
  (delivered or not), so the app shows it even where Web Push is blocked:

  ```json
  { "id": 42, "title": "…", "body": "…", "sent_at": "2026-07-01T10:00:00Z", "type": "communication",
    "url": "/tasks/7", "icon": "/icon.png" }
  ```

  `url` and `icon` are left out when empty; `sent_at` is the message's creation time; `type` is
  the message type (`"communication"` by default). Until 3.19.0 the backend never sent anything on
  this channel.

## ActivityLogChannel (record changes)

### Off by default

Since 3.13.0 the channel exists only when an administrator turns it on, per installation:
RailsAdmin → Settings, namespace `action_cable`, key `broadcast_record_changes`, value `true`
(seeded as `false`; `true`, `1`, `yes`, `on` count as on). The backend picks a change up within a
minute, no restart needed.

When it is off, subscribing is **rejected**. Handle it, so the app keeps working without live
updates:

```javascript
consumer.subscriptions.create("ActivityLogChannel", {
  rejected() {
    // Record-change messages are not enabled on this installation: don't wait for them
    // (refresh on user action or poll the REST API instead).
  },
  received(message) {
    if (message.topic !== "record") return;
    // see "Message" below
  },
});
```

### Message

One message per created, updated or destroyed record (and per save refused by validation), for every model
except users, roles and the models the backend switches off:

```json
{
  "topic": "record",
  "action": "update",
  "class": "Task",
  "id": 415,
  "success": true,
  "valid": true,
  "errors": []
}
```

| Key | Meaning |
| --- | --- |
| `topic` | always `"record"` for these messages |
| `action` | `"create"`, `"update"` or `"destroy"`; for a failed validation, `"create"` (new record) or `"update"` |
| `class` | the backend model name (`"Task"`, `"TimeTable"`, …) |
| `id` | the record's id; `null` for a failed validation of a record never saved |
| `success` | `true` when the change was committed, `false` when it was rolled back or invalid |
| `valid` | `false` only for a failed validation |
| `errors` | the validation messages when `valid` is `false`, otherwise `[]` |

**The message never contains the record's attributes.** To show the new data, read it through the
REST API as usual (e.g. `GET /api/v2/tasks/415`, or reload the list you are showing): that call
applies the current user's permissions, so each user sees only what they are allowed to see. A
`404`/`403` on that call means the record is gone or not visible to this user: drop it from the view.

Every connected user receives every message, whatever their role, so treat a message as "something
changed, maybe check", not as "this concerns you":

- filter by `class` (and `id`) to the data the current screen shows, and ignore the rest;
- debounce: one save can produce several messages, and an import can produce thousands; refresh at
  most once per short interval;
- `success: false` with `valid: true` means the change was rolled back: there is nothing new to read.
- Messages are best-effort: if the backend cannot send one (e.g. its database unreachable) the change still
  happens and the message is simply lost, and nothing is replayed after a reconnect. After a
  reconnection, reload what the screen shows instead of relying on having seen every message.

### Connection check

A client can check that the channel answers by sending a message on its own subscription:

```javascript
subscription.send({ namespace: "subscriptions", message: "ping", topic: "ping" });
// received(): { message: "ActionCable is connected and received: ping", topic: "ping" }
```

The answer goes to the sender only.

## What changed in 3.13.0

- `ActivityLogChannel` is off unless `action_cable.broadcast_record_changes` is `true`; when off,
  the subscription is rejected.
- The message has no `record` key any more, and a new `id` key: read the data via REST.
- The answer to a client's `subscriptions` message goes to that client only.
- A failed validation reports `action` `"create"` or `"update"` (it used to report `"destroy"`).

If a frontend used `message.record`, switch it to a REST read of `message.class`/`message.id` before
the installation turns the channel on. `PushNotificationChannel` and the connection itself did not
change.

## Checklist

- [ ] The consumer URL is rebuilt with the latest JWT on every (re)connection, and dropped on logout.
- [ ] `ActivityLogChannel` subscriptions implement `rejected()` and the app works without them.
- [ ] Nothing reads `message.record`; data comes from REST calls.
- [ ] Messages are filtered by `class`/`id` and refreshes are debounced.
- [ ] `PushNotificationChannel` is subscribed with the connected user's own `user_id`/`subscriber_id`.
