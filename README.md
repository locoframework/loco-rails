![logo](https://raw.githubusercontent.com/artofcodelabs/artofcodelabs.github.io/master/assets/ext/loco_logo_trans_sqr-300px.png)

> Rails is cool. But modern web needs Loco-motive.

# 🧐 What is Loco-Rails?

**Loco-Rails** is a lightweight [Rails engine](http://guides.rubyonrails.org/engines.html) for real-time communication between back-end and front-end. It's an abstraction on top of [ActionCable](https://guides.rubyonrails.org/action_cable_overview.html) — you don't have to write channels or ActionCable code directly. Loco handles the plumbing so you can focus on what to send, not how.

## Why Loco over plain Rails/ActionCable?

Plain ActionCable gives you raw WebSockets. Everything else you build yourself. Loco ships the "everything else":

| Concern | Plain Rails + ActionCable | Loco-Rails |
| --- | --- | --- |
| **Channels** | Write a custom `Channel` class per stream; manage subscriptions | Built-in `NotificationCenterChannel` (internal to Loco — you never touch it) handles all streams. Zero channels to write. |
| **Targeted delivery** | Broadcast to a named stream; you track who subscribed where | `Loco.emit(..., to: user)` / `to: [Admin]` / `to: 'token'` — routing by resource, class, or token |
| **Offline clients** | Broadcast is fire-and-forget. Messages sent while offline are lost | Notifications persisted in DB; fetched on reconnect — and told when it was offline longer than the DB keeps them |
| **WebSocket unavailable** | No fallback — client sees nothing | Auto-switches to HTTP polling via `/notification-center` |
| **Server → browser dispatch** | Wire each subscription/handler manually per channel | One `NotificationCenter` callback receives every message; switch on `payload.type` (e.g., `"Article created"`, `"USER_CONFIRMED"`) — all routing in one place |
| **Browser → server messages** | Write channel `receive` per stream | One `NotificationCenter.call` hook for all incoming messages |
| **Permission-aware routing** | Auth per-channel; you gate every subscribe | `loco_permissions` array identifies connection; `to:` respects it |
| **Group broadcasts** | Manage streams and membership manually | Communication Hubs — virtual rooms in Redis, add/remove members, broadcast with one call |
| **Connection tracking** | ActionCable doesn't track individual tabs | Each connection gets a UUID; messages target the exact tab |
| **Idempotency** | Write your own dedup | Built-in via idempotency keys on emit |

**Bottom line**: plain ActionCable is a WebSocket transport. Loco is a real-time delivery system — transport + persistence + routing + reconnection semantics, all in one API (`Loco.emit`).

```text
Loco
|
|--- Loco-Rails (back-end, this gem)
|
|--- Loco-JS (front-end)
        |
        |--- Loco-JS-Model (model layer, can be used standalone)
```

[**Loco-JS-Model**](https://github.com/locoframework/loco-js-model) lets you define JavaScript classes that mirror your Rails models (e.g., `Article`, `Comment`). Combined with [**Loco-JS**](https://github.com/locoframework/loco-js) and **Loco-Rails**, you subscribe to these front-end models and get notified in the browser when the corresponding record is created/updated on the server.

It allows you to:

- send messages over WebSockets in both directions with a single line of code on each side
- subscribe to front-end models — when a Rails record changes, subscribers are notified automatically
- persist notifications in the database so clients receive missed messages after reconnecting
- respect permissions — deliver messages only to recipients signed in as a given resource (e.g., a specific user or admin)
- group recipients into Communication Hubs (virtual rooms)

See [docs/EXAMPLES.md](docs/EXAMPLES.md) for a full chat room example showing back-end and front-end working together.

# 🤝 Dependencies

- Ruby >= 3.3.0
- Rails >= 8.0
- [Redis](http://redis.io) — stores WebSocket connection state and hub membership. Required for all real-time flows (`Loco.emit`, hubs).
  This is Loco's own store (`c.redis_instance`), independent of the ActionCable adapter.
  Any adapter in `config/cable.yml` works — including Rails 8's default `solid_cable` — but Redis is still needed alongside it.
  [AnyCable](https://anycable.io) works too.
  With its HTTP broadcast adapter, a `Loco.emit` from a short-lived process (`bin/rails runner`, a rake task) is lost unless the process calls `AnyCable.broadcast_adapter.shutdown` before it exits: the adapter sends from a background thread that nothing flushes at exit.

# 📥 Installation

1️⃣ Add to your Gemfile:

```ruby
gem 'loco-rails'
gem 'redis' # Loco doesn't depend on it, so bring your own client
```

2️⃣ Run:

```bash
bundle install
bin/rails generate loco:install
bin/rails db:migrate
```

3️⃣ Install the front-end part:

```bash
npm install loco-js --save
```

See [Loco-JS documentation](https://github.com/locoframework/loco-js#-installation) for front-end setup.

Keep the MAJOR version the same between Loco-Rails and Loco-JS to maintain compatibility.

_Look inside `test/dummy/` for a reference setup._

# ⚙️ Configuration

`loco:install` generates/injects four things you must review and customize:

## 1. `config/initializers/loco.rb`

```ruby
Loco.configure do |c|
  c.log_level = :info               # Loco controller log level — set :error to silence noise (default: :info)
  c.notifications_size = 100        # max notifications returned at once — must equal Loco-JS `notifications.size` (default: 100)
  c.notifications_retention = nil   # how long your garbage collector keeps notifications, e.g. 1.hour — a client offline longer is told about the gap (default: nil, never told)
  c.app_name = "loco_#{Rails.env}"  # Redis key prefix — keeps envs isolated (default: "loco_#{Rails.env}")
  c.redis_instance = Redis.new      # required — Loco never creates a client itself, so every real-time call fails without one (default: nil)

  # Signed-in resources Loco should be aware of. Called with the current
  # context (controller or ActionCable connection). Must return an array.
  c.resources = ->(ctx) { [ctx.try(:current_user), ctx.try(:current_admin)] }
end
```

## 2. `ApplicationController` — include `Loco::Permissions::Controller`

One-liner mixin. The resource list comes from `c.resources` in the initializer.

```ruby
class ApplicationController < ActionController::Base
  include Loco::Permissions::Controller
end
```

## 3. `ApplicationCable::Connection` — include `Loco::Permissions::Connection`

Same idea for WebSockets.
Each connection is identified by `[SecureRandom.uuid, *identifiers]`, e.g. `["9f2c…", "user:1", "admin:2"]`, one identifier per signed-in resource from `c.resources`.
Identifiers rather than records: a pong or a disconnect never loads a record, which matters where every WebSocket command restores the connection from its identifiers (AnyCable).
Assigning `loco_permissions` yourself instead of including the mixin, use the same shape: identifier strings, not records.
The UUID gives the connection a unique anonymous identity so Loco can:

- track connections that aren't tied to a signed-in user (token-based subscribers)
- route messages to the exact browser tab, not "all connections of user X"
- clean up stale connections in Redis by UUID

Why `SecureRandom`: the UUID is minted on the server, independently by every process, with no shared counter to coordinate.
A counter or `object_id` repeats across processes and restarts, so a new connection could inherit a dead one's Redis entries and receive its messages.
A random UUID never collides, can't be predicted, and is never derived from the user — two tabs of the same user always get different ones.

The mixin auto-runs `identified_by :loco_permissions` and prepends a wrapper that assigns `self.loco_permissions` before your `connect` body runs.
Your `connect` only handles authentication.
Connections without any signed-in resource are rejected via `reject_unauthorized_connection`.

```ruby
module ApplicationCable
  class Connection < ActionCable::Connection::Base
    include Loco::Permissions::Connection

    def connect
      reject_unauthorized_connection unless current_user || current_admin
    end

    def current_admin
      defined?(Admin) && Admin.find_by(id: cookies.signed[:admin_id])
    end

    def current_user
      defined?(User) && User.find_by(id: cookies.signed[:user_id])
    end
  end
end
```

## 4. `app/services/loco/notification_center.rb`

Handler for messages sent **from the browser to the server** over WebSocket. Fill in `call` to route incoming messages. See the [Receiving messages from the front-end](#-receiving-messages-from-the-front-end) section below.

```ruby
module Loco
  class NotificationCenter
    class << self
      def call(permissions, payload)
        # handle messages here
      end
    end
  end
end
```

## 5. Routes

`loco:install` also mounts the engine for notification polling:

```ruby
mount Loco::Engine => '/notification-center'
```

This endpoint is hit when WebSocket is unavailable — clients fetch missed persisted notifications via HTTP.

# 🎮 Usage

## 📡 Emitting messages — `Loco.emit`

`Loco.emit` is the single entry point for sending messages.
Inside a transaction (e.g. an `after_save` callback), it waits until the transaction commits.
If it rolls back, nothing is stored or sent.

It supports two modes:

### Notification mode (persisted)

Emits a notification about a resource event (e.g., _the post was updated_, _the ticket was validated).
If a WebSocket connection is established — message is sent this way.
If not — it's delivered via AJAX polling.
Switching between available methods is done automatically.
Notifications are persisted in the `loco_notifications` table, so **clients receive missed messages after reconnecting** —
as long as the rows haven't been garbage-collected yet (see Garbage collection).

```ruby
Loco.emit(payload, to: [article.user, Admin, 'a54e1ef01cb9'], subject: article)
```

With `subject:` it's similar to Turbo's [`broadcasts_to`](https://rubydoc.info/github/hotwired/turbo-rails/Turbo/Broadcastable/ClassMethods#broadcasts_to-instance_method): a record announces its own changes to whoever follows it.
The differences: Loco sends data (`{ type, payload }`), not rendered HTML, you call it explicitly instead of declaring it on the model, and the notification is persisted, so offline clients catch up.

Arguments:

1. **payload** (required) — a Hash serialized to JSON. It must name the message — one of two conventions, or `ArgumentError` is raised:
    - `:event` — paired with `:subject` (ActiveRecord instance). Front-end receives `"{ModelName} {event}"` (e.g., `"User confirmed"`). Routed via `subscribe({ to: Model })` from [Loco-JS](https://github.com/locoframework/loco-js) using models defined with [Loco-JS-Model](https://github.com/locoframework/loco-js-model).
    - `:type` — convention when there is no model subject. Front-end receives the raw `type` string (e.g., `"USER_CONFIRMED"`). Typically dispatched in a central `NotificationCenter` switch.
1. Keyword arguments:
    - **`:to`** (required) — recipients. Single object or array. Accepts:
        - **model instance** (e.g., `user`) — delivers to that specific signed-in resource
        - **class** (e.g., `User`, `Admin`) — delivers to all signed-in instances of that class
        - **string token** (e.g., `'a54e1ef01cb9'`) — delivers to any front-end client that subscribed to that token via `getWire().token = "a54e1ef01cb9"`. Useful for anonymous/guest users or custom grouping without a Hub.
    - **`:subject`** (optional) — what the event is about. Accepts:
        - **ActiveRecord instance** (e.g., `article`)
        - **`[Class, id]` tuple** (e.g., `[Article, 42]`) — avoids allocating an AR instance just for metadata
        - **Class** (e.g., `Article`) — when there's no specific record id

        When provided, the `id` (if any) is merged into the payload and the notification is routable via front-end model subscribers.

On the front-end, all messages (both `:event` and `:type` based) are routed through `NotificationCenter` — a central callback you pass during initialization:

```javascript
// frontend/js/initializers/loco.js

import { init } from "loco-js";
import { createConsumer } from "@rails/actioncable";
import Article from "models/Article";
import Room from "models/Room";

const loco = init({
  cable: createConsumer(),
  models: [Article, Room],
  notificationCenter: async (data) => {
    const { type, payload } = data;
    switch (type) {
      case "USER_CONFIRMED":           // :type message — no model subject
        window.location.href = "/user/sessions/new?event=confirmed";
        break;
      case "Article created":          // :event message — "{ModelName} {event}"
        handleArticleCreated(payload);
        break;
    }
  },
});

export default loco;
```

Loco-JS also passes its own lifecycle signals to `notificationCenter`, as `{ loco: "…" }` with no `type`:

| signal | when |
| --- | --- |
| `{ loco: "connected" }` | the WebSocket connected (or reconnected) |
| `{ loco: "disconnected" }` | the WebSocket dropped — Loco-JS falls back to polling |
| `{ loco: "rejected" }` | the server rejected the connection (`reject_unauthorized_connection`) |
| `{ loco: "gap" }` | the client was offline longer than `c.notifications_retention` (see Garbage collection) |

Ignore the ones you don't need — a `switch (type)` skips them, since `type` is `undefined`.

For model-specific subscriptions, you can also use `subscribe` from [Loco-JS](https://github.com/locoframework/loco-js) — useful when a view only cares about certain models. One callback can handle multiple models; the `type` string differentiates:

```javascript
import { subscribe } from "loco-js";
import Article from "models/Article";
import Comment from "models/Comment";

const receivedNotification = (type, payload) => {
  switch (type) {
    case "Article confirmed":
      break;
    case "Comment created":
      break;
  }
};

subscribe({ to: Article, with: receivedNotification });
subscribe({ to: Comment, with: receivedNotification });
```

See [Loco-JS — Receiving messages](https://github.com/locoframework/loco-js#-receiving-messages) for details.

### Direct mode (WebSocket only, not persisted)

Sends a message directly via WebSocket. Not stored in DB — if the client is offline, the message is lost.

```ruby
Loco.emit({ type: 'NEW_MESSAGE', message: 'Hi!' }, to: [hub, admin], ws_only: true)
```

⚠️ Loco uses ActiveJob (`:loco` queue) when broadcasting to a class (e.g., `to: [User]`) or to `:all` — these fan out to all connected clients of that type. When you target a specific user (e.g., `to: user`), the message is sent inline without a job. This is transparent — you use the same `Loco.emit` API either way.

## 🗑️ Garbage collection

Periodically delete old notifications to keep the `loco_notifications` table manageable.
Set `c.notifications_retention` and delete by it:

```ruby
class GarbageCollectorJob < ApplicationJob
  queue_as :default

  after_perform do |job|
    GarbageCollectorJob.set(wait_until: 1.hour.from_now).perform_later
  end

  def perform
    Loco::Notification.where('updated_at < ?', Loco::Config.notifications_retention.ago).in_batches.delete_all
  end
end
```

⚠️ **A client offline for longer than the retention can miss notifications** — they were deleted before it fetched them.
Loco can't re-deliver those, but it tells the client.
The fetch that catches it up returns `gap: true`.
Once caught up, Loco-JS passes `{ loco: "gap" }` to `notificationCenter`.
Reload whatever the page shows from the server then:

```js
notificationCenter: (notification) => {
  if (notification.loco === "gap") location.reload();
},
```

A client that's online but receives nothing doesn't count as offline.
Pings and empty fetches keep its sync point fresh.
Without `c.notifications_retention`, there is no gap signal.

## 🏘️ Communication Hubs

Virtual rooms for grouping recipients. Members stored in Redis. Hubs expand to their members when passed to `Loco.emit` — works in both persisted and `ws_only: true` modes.

```ruby
hub = Loco.add_hub('room_1', [user1, user2])  # create with members
hub = Loco.get_hub('room_1')                  # retrieve
Loco.del_hub('room_1')                        # destroy
```

Members can be records, classes or string tokens.
A class member (e.g. `Loco.add_hub('staff', [Admin])`) stands for every signed-in instance of that class.

Send a message to all hub members (plus any extra recipients):

```ruby
hub = Loco.get_hub('room_1')
admin = Admin.find(1)

Loco.emit(
  { type: 'NEW_MESSAGE', message: 'Hi all!', author: 'system' },
  to: [hub, admin]
)
```

Hub instance methods: `name`, `members`, `raw_members`, `add_member(member)`, `del_member(member)`, `include?(member)`, `destroy`

Note: `members` performs DB queries to fetch full objects.
`members(shallow: true)` skips them: it builds unsaved instances with only `id` set, and includes records that no longer exist (where `members` gives `nil`).
Use `raw_members` for the lightweight `"{class}:{id}"` form stored in Redis.

## 🔌 Live connections

To see who's connected right now, e.g. from the Rails console:

```ruby
Loco.connections
# => { "admin:1" => ["9f2c…"], "user:1" => ["3b7e…", "c41a…"] }
```

Keys are the signed-in resources (`"{class}:{id}"`, or a token), values are the UUIDs of their live connections (one per browser tab).
Connections whose ping expired are left out.

## 🛰 Receiving messages from the front-end

Messages sent from the browser via WebSocket are received by `Loco::NotificationCenter` (generated at `app/services/loco/notification_center.rb`).

The `NotificationCenter.call` class method is called for each message with 2 arguments:

1. **permissions** — a hash of signed-in resources (keys: lowercase class names, values: instances), as defined in `ApplicationCable::Connection#loco_permissions`; records are loaded for each message, and one deleted since the connection opened is left out
2. **payload** — the sent payload

See [working example](https://github.com/locoframework/loco-rails/blob/master/test/dummy/app/services/loco/notification_center.rb).

## 🌱 Seeding a page — `loco_model_records`

Renders the snapshot a client-side model layer hydrates from. Pass the model name and its records:

```erb
<%= loco_model_records "Article", @articles.map { |a|
  { id: a.id, title: a.title, comments_count: a.comments.count }
} %>
```

It emits:

```html
<script type="application/json" data-model="Article" data-as-of="2026-09-14T04:20:50.577026Z">[{"id":1,"title":"Hello","comments_count":2}]</script>
```

JSON is escaped with `json_escape`, so nothing in the data can close the script tag.

### Why `data-as-of`

A rendered page and the notification stream are two writers to one client-side store, and the page is only authoritative **as of the moment it was rendered**. Hydration replaces the collection, so a notification handled while the page was still in flight gets erased:

```
T0  request starts           data-as-of = T0
T1  query runs               snapshot = world as of T1
T2  notification created     client applies it
T3  page hydrates            snapshot replaces it — the T2 write is gone
```

`data-as-of` is a position on the **same clock as a notification's `loco.synced_at`**, so the client can replay exactly the notifications the snapshot does not already contain — those stamped at or after it.
Both trail the real moment by the same 5 seconds (see [Overlap](#polling-get-notification-center)), so the client compares them as-is. Without a cutoff you must either replay nothing (the write stays lost) or replay everything (a round trip per handler, on every navigation).

It is captured in a `prepend_before_action`, **before the action queries anything** (`Loco::Current.as_of`), so it can never be later than the data it describes. Erring early costs a redundant replay; erring late loses the write.

### On the client

Every notification carries its own position on the clock — `loco.synced_at` — on both the polling and WebSocket paths. With [Loco-JS](https://github.com/locoframework/loco-js) and [Simplicit](https://github.com/artofcodelabs/simplicit):

```js
start({
  models: [Article],
  onHydrate: (asOf) => getLoco().replaySince(asOf),
});
```

⚠️ **Replayed handlers must be idempotent.** Assign absolute values the server sent, never deltas — `commentsCount: payload.comments_count`, not `record.commentsCount + 1`. A relative write double-counts on replay, and cannot be reconciled against a cutoff at all. Absolute writes also stop a *missed* notification from causing permanent drift.

Only notifications tied to a record (`obj_class` + `event`) are replayed. Transient ones — a chat message, `ws_only: true` — are not state, so re-delivering one would duplicate it.

## 🔌 Wire format

[Loco-JS](https://github.com/locoframework/loco-js) speaks this for you — it matters only if you write your own client or debug the traffic.

### Notification

Every notification has one shape — persisted or `ws_only`, over WebSocket or polling:

```json
{
  "loco": {
    "idempotency_key": "3f9c…",
    "synced_at": "2026-10-14T09:59:55.123456Z"
  },
  "type": "created",
  "payload": { "title": "Hello" },
  "obj_class": "Article",
  "obj_id": 42
}
```

| field | meaning |
| --- | --- |
| `loco.idempotency_key` | shared by every copy of one emit (one row per recipient) — the client drops repeats. Yours if you passed `idempotency_key:`, generated otherwise |
| `loco.synced_at` | the notification's position on the clock — `updated_at` (when it was broadcast) minus the overlap (see below). The client resumes fetching from it and compares it with `data-as-of` for `replaySince`. `null` for `ws_only`: no row, no position |
| `type` | the payload's `:event` or `:type`, as given |
| `payload` | what you emitted, minus `event` / `type` / `idempotency_key` |
| `obj_class`, `obj_id` | the `subject:` — `null` without one; `obj_id` is `null` for a class subject |

Loco-JS always hands it to `notificationCenter` as `{ type, payload }`.
With a subject, `type` is prefixed with the model name — `"Article created"` — and the notification also reaches that model's subscribers.
With a record subject, Loco-JS merges `obj_id` into `payload` as `id`.

A persisted notification is stored as one `loco_notifications` row per recipient: `data` = `payload`, `event` = `type`, plus `idempotency_key`, `obj_class`, `obj_id` and the recipient columns.
`data` is `jsonb` on PostgreSQL — binary, so it can be queried and indexed — and `json` on MySQL/SQLite.

### WebSocket (`Loco::NotificationCenterChannel`)

Every server message has a `loco` key. A notification also carries `type` / `payload`; control messages carry only `loco`:

| direction | message | when |
| --- | --- | --- |
| server → client | `{ "loco": { "uuid": "…" } }` | on subscribe — the connection's id, sent back when polling |
| client → server | `{ "loco": { "pong": true } }` | after connecting and after every ping — keeps the connection registered |
| server → client | `{ "loco": { "ping": true, "synced_at": "…" } }` | in reply to a pong — every notification broadcast before it has been delivered, so the client moves its sync point to `synced_at` |
| client → server | anything else | passed to `NotificationCenter.call(permissions, payload)` |

### Polling (`GET /notification-center`)

Used while the WebSocket is down, and on every (re)connect to catch up on what was missed.

```http
GET /notification-center?synced_at=2026-10-14T10:00:00.123456Z&token=…&uuid=…
```

```json
{ "notifications": [ { …notification… } ], "synced_at": "2026-10-14T10:00:05.000000Z", "gap": false }
```

- `synced_at` (request) — the client's sync point; only notifications with a newer `updated_at` are returned. `null` (no sync point yet) returns none, just a fresh `synced_at` to send next time
- `synced_at` (response) — the next sync point: 5 seconds ago, since a short page holds every row up to now.
  A full page (`c.notifications_size`) ends at its newest `updated_at` — fetch again right away
- `gap` (response) — `true` when the request's `synced_at` is older than `c.notifications_retention`.
  Rows after it may already be deleted, so the client should reload its data

**Overlap.** `updated_at` order isn't commit order — a row stamped earlier can commit after a newer one was already fetched.
So the sync point trails by 5 seconds (`Loco::Notification::Fetch::OVERLAP`) — in `synced_at` from a fetch and in `loco.synced_at` over WebSocket.
The next fetch re-sends that window, and the client drops the repeats by `idempotency_key`.
Because emits wait for the surrounding transaction to commit, the window is usually milliseconds; the 5 seconds also absorbs clock skew between app servers.

**Queued notifications.** A notification `to:` a class or `:all` is delivered from the `:loco` queue, so a newer one sent inline can reach clients first and move their sync point past it.
That's why notifications are fetched by `updated_at`, not `created_at`: the job restamps the row's `updated_at` just before it broadcasts.
Every sync point the server hands out is at least 5 seconds old, so a row broadcast later is always newer than it.
A client that dropped off the WebSocket before the job ran fetches it on its next poll — on every device and tab, since nothing is tied to a connection.

# 👩🏽‍🔬 Development

## Tests

Redis runs on port 6380 (`docker-compose.yml`); the integration tests drive a headless Chrome.

```bash
bundle install
docker compose up -d redis
bin/rails db:create
bin/rails test
```

## The dummy app

`test/dummy` is a reference app with a UI.
Its front-end bundle is committed; rebuild it with `npm install && npm run build` after changing `test/dummy/frontend`.

```bash
cd test/dummy
bin/rails db:prepare db:seed  # admin: admin@example.com / secret
bin/rails server -b 127.0.0.1
```

## The dummy app on AnyCable

Install [anycable-go](https://docs.anycable.io/anycable-go/getting_started) (`brew install anycable-go`).
`ANYCABLE=1` switches the app to AnyCable; anycable-go calls it over HTTP RPC and listens for broadcasts on port 8090.
Run each in its own terminal:

```bash
cd test/dummy && ANYCABLE=1 bin/rails server -b 127.0.0.1
```

```bash
anycable-go --host=127.0.0.1 --rpc_host=http://127.0.0.1:3000/_anycable \
  --broadcast_adapter=http --http_broadcast_port=8090
```

Open `http://127.0.0.1:3000`, not `localhost` or a puma-dev domain: the WebSocket goes to `127.0.0.1:8080`, and the session cookie only travels to the host the page came from.

# 📈 Changelog

## Major releases 🎙

### 7.0 _(2026-04)_

- **Breaking:** requires Rails >= 8.0 — 7.2 reached end of life on 2026-08-09
- **Breaking:** `Loco::Emitter` removed — use `Loco.emit`, `Loco.add_hub`, etc.
- **Breaking:** `loco_notifications.data` column changed from `text` to native JSON (`jsonb` on PostgreSQL, `json` on MySQL/SQLite). Model-level `serialize :data, coder: JSON` removed — the adapter now (de)serializes natively. If upgrading, generate a migration to change the column type:

    ```ruby
    class ChangeLocoNotificationsDataToJson < ActiveRecord::Migration[8.0]
      def up
        if connection.adapter_name == 'PostgreSQL'
          # `using:` tells PG how to cast existing TEXT values to jsonb.
          # Without it, ALTER COLUMN fails on non-empty tables.
          change_column :loco_notifications, :data, :jsonb, using: 'data::jsonb'
        else
          change_column :loco_notifications, :data, :json
        end
      end

      def down
        change_column :loco_notifications, :data, :text
      end
    end
    ```

- **Breaking:** `Loco::Config#silence_logger` removed — use `c.log_level = :error` (or higher) to silence
- **Breaking:** `GET /sync-time` removed — the sync time comes back with every notification fetch. **Requires loco-js >= 7.0.** Keep both libraries on the same major version: loco-js <= 6.3.0 calls this endpoint on init and after every WS disconnection, and treats a 404 as neither success nor failure, so it silently stops polling (WebSocket traffic still flows, which makes it easy to miss). During the upgrade deploy, tabs still running an old bundle lose polling until the page is reloaded
- Added `loco_model_records` view helper — renders a `<script type="application/json" data-model="...">` snapshot stamped with `data-as-of`, so a client can replay the notifications the snapshot predates. **Requires loco-js >= 7.0**
- Added `c.log_level` config option (default `:info`)
- `:subject` now accepts `[Class, id]` tuple — avoids `Klass.new(id: x)` allocation when only metadata is needed
- Added `Loco::Permissions::Controller` and `Loco::Permissions::Connection` mixins. Both consume `c.resources = ->(ctx) { [...] }` config (declared once, used in both contexts). Connection mixin auto-runs `identified_by :loco_permissions` and assigns `[SecureRandom.uuid, *identifiers]` (`"user:1"`) before `connect`, so a pong never loads a record
- **Breaking:** a connection's `loco_permissions` holds identifiers, not records: `[SecureRandom.uuid, "user:1", "admin:2"]`.
  Include `Loco::Permissions::Connection`, or build that array yourself — an older manual definition assigning records (`[SecureRandom.uuid, current_user]`) no longer works.
  `NotificationCenter.call` still gets records, loaded for each message
- New format: `Loco.emit(payload, to: recipients, ws_only: true, subject: target)`
- **Breaking:** one wire format for every notification — persisted or `ws_only`, over WebSocket or polling:
  `{ loco: { idempotency_key:, synced_at: }, type:, payload:, obj_class:, obj_id: }`.
  `type` is the payload's `:event` or `:type`; the client prefixes it with `obj_class` when there is one.
  `loco.synced_at` is the notification's position, 5 seconds behind `updated_at` — when it was broadcast; it's `nil` for `ws_only`, so that never moves the sync point.
  `data-as-of` is shifted by the same 5 seconds, so the client compares the two without any time arithmetic.
  `GET /notification-center` returns `{ notifications: [...], synced_at: }`.
  **Requires loco-js >= 7.0**
- **Breaking:** `loco_notifications.data` stores only the emitted payload; the message name goes to `event` (`:event` or `:type`) and the key to a new `idempotency_key` column. Run `bin/rails loco:install:migrations && bin/rails db:migrate`. Rows written before the migration are still read correctly
- `Loco.emit` returns the idempotency key in both modes
- Inside a transaction, `Loco.emit` delivers once it commits, and never for a rollback — before, a rolled-back `after_save` emit had already reached clients
- Polling never moves the sync point past rows the client hasn't seen, and keeps it 5 seconds behind so rows committed out of order are still fetched. **Requires loco-js >= 7.0**
- Added `c.notifications_retention`.
  A fetch whose `synced_at` is older returns `gap: true` — rows the client never saw may already be garbage-collected.
  Loco-JS passes it to `notificationCenter` as `{ loco: "gap" }`.
  To keep idle clients from looking offline, a ping carries `loco.synced_at`.
  A short page moves the sync point to 5 seconds ago, even when it's empty.
  **Requires loco-js >= 7.0**
- A notification `to:` a class or `:all` is no longer lost when it waits in the `:loco` queue longer than 5 seconds while the WebSocket drops.
  Notifications are fetched by `updated_at`, which the job restamps just before it broadcasts.
  The `created_at` indexes on `loco_notifications` move to `updated_at` — run `bin/rails loco:install:migrations && bin/rails db:migrate`, and delete old notifications by `updated_at` (see Garbage collection above)
- **Breaking:** the payload must name the message — `:event` or `:type`. `Loco.emit` and `Loco.emit_to` raise `ArgumentError` otherwise, and `notificationCenter` always receives `{ type, payload }`
- **Deprecation:** formats other than above will become unsupported in Loco-Rails 8
- **Deprecation:** `Loco.emit_to` will be removed in Loco-Rails 8
- `NotificationCenter.call(permissions, payload)` replaces `NotificationCenter#received_message` as the hook for incoming messages. The instance method is still used as a fallback when `.call` isn't defined
- **Deprecation:** `NotificationCenter#received_message` will be removed in Loco-Rails 8
- Internal classes renamed: `Loco::Broadcaster` → `Loco::Notify`, `Loco::Sender` → `Loco::Broadcast`
- **Deprecation:** `Loco::SenderJob` is now `Loco::BroadcastJob`.
  The old name still runs jobs queued before the upgrade, and will be removed in Loco-Rails 8

### 6.1 _(2022-09-04)_

- All `Loco::Emitter` methods available as `Loco` module functions
- **Deprecation:** `Loco::Emitter` will be removed in Loco-Rails 7

### 6.0 _(2022-02-03)_

- Rails 7 and Ruby 3.1 support
- Drops Ruby 2.6

### 5.0 _(2020-12-23)_

- **Breaking:** Redis required in dev env when using ActionCable
- **Breaking:** Internal Redis data structures changed — `FLUSHDB` recommended

### 4.0 _(2020-07-26)_

- **Breaking:** `received_signal` renamed to `received_message` in `NotificationCenter`
- **Breaking:** `Loco.configure` requires a block

# 📜 License

Loco-Rails is released under the [MIT License](https://opensource.org/licenses/MIT).

# 👨‍🏭 Author

Zbigniew Humeniuk from [Art of Code](http://artofcode.co)
