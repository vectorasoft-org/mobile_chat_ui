# VSChatWidget — Mobile Developer Guide

`vs_chat_flutter` is a **one-shot chat plugin** for Flutter apps. You declare
your chat API and your look **once**. The package provides the rest: the
conversation list, starting a chat, the room, attachments, voice notes,
live messages, reconnects, and a Telegram-style Media / Files / Members panel.

It is the Flutter twin of the web widget (`vschat.js`). Both talk to the same
host API and the same chat-service, so a room opened on the web and one opened
in the app are the **same room**.

> **Design rule: the package is generic.** It does not know what a "parcel",
> "payout" or "merchant" is. Your backend (the *host*) decides what a chat is
> about and who is in it. The package only shows what the host returns. The
> same widget serves delivery support, a helpdesk, internal staff rooms or an
> AI assistant.

---

## 1. How it fits together

```
 ┌──────────── your app ────────────┐
 │  VSChatWidget / VSChatButton     │
 │            │                      │
 │        VSChat (facade)            │
 └────┬─────────────────────┬────────┘
      │ HTTPS + your login   │ Socket.IO (api key + one-time token)
      ▼                      ▼
 ┌─────────────┐      ┌───────────────┐
 │  Host API   │─────▶│  chat-service │   the host holds the app secret;
 │ (e.g. DMS)  │secret│  (generic)    │   the phone never sees it
 └─────────────┘      └───────────────┘
```

| Concern | Who does it |
|---|---|
| What a chat is about (topic), who is in it (members), may this user open it | **Host API** |
| Minting the one-time socket token for this user | **Host API** (with the app secret) |
| Storing uploads, serving file bytes to members only | **Host API**, which proxies chat-service |
| Messages, history, live delivery, deletes | **chat-service** over the socket |
| Every screen and interaction | **This package** |

The phone never asserts who it is. The host derives the user from the
login token on every call, and chat-service verifies the socket token the
host minted.

---

## 2. Install

`pubspec.yaml`:

```yaml
dependencies:
  vs_chat_flutter:
    git:
      url: https://github.com/vectorasoft-org/mobile_chat_ui.git
      ref: <pinned commit>   # pin a commit; move all apps together
```

To work on the package locally, use a git-ignored `pubspec_overrides.yaml`.
Never put a `path:` in `pubspec.yaml`.

```yaml
dependency_overrides:
  vs_chat_flutter:
    path: ../../Packages/mobile_chat_ui
```

Platform permissions (microphone, camera, photos, location) are listed in the
package [README](../README.md#platform-setup).

**The room sizes itself with `flutter_screenutil`**, so the app must wrap its
`MaterialApp` in `ScreenUtilInit(designSize: ..., builder: ...)`. Without it
the room fails with `LateInitializationError: Field '_data' has not been
initialized` the moment it opens. (The HOU apps already do this; a new host
must too.)

Import everything from one place:

```dart
import 'package:vs_chat_flutter/vs_chat_flutter.dart';
```

---

## 3. Quick start (three touch points)

### 3.1 Declare once, at app start

```dart
void initAppChat() => VSChat.init(
      VSChatOptions(
        api: apiDio,                                   // your authenticated Dio
        authorization: () => XAuth.instance.authorization,
        theme: ChatTheme.brand(const Color(0xFFEC1D27)),
        language: () => currentLanguageCode,           // 'en' | 'km'
      ),
    );
```

Call `initAppChat()` in `main()` before `runApp`. Calling `VSChat.init` again
later replaces the options, for example after a language or brand change.

### 3.2 The Chat page (menu item, tab or drawer)

```dart
Get.to(() => const VSChatWidget());          // or Navigator.push(...)
```

### 3.3 A chat icon on a row (a parcel, an order, a payout)

```dart
VSChatButton(topic: 'package', subjectId: parcel.id.toString())
// or, from your own icon:
onTap: () => VSChat.start(context, topic: 'package', subjectId: id),
```

### 3.4 A tapped push notification ("someone is waiting in chat")

```dart
VSChat.reopen(context, data['channel_id']);
```

That is the whole integration. The reference is a single file of about 50
lines in each app (`app_chat.dart` in hou-driver-v5 and hou-merchant-v5).

### 3.5 Unread badge and alerts

```dart
VSChatInbox.start();                                  // after sign-in (Home's initState)
VSChatUnreadBadge(child: Icon(Icons.chat_bubble));    // any chat icon: live total
VSChatInbox.refresh();                                // "I may have missed something"
VSChatInbox.stop();                                   // on sign-out
```

One light socket, joined to no room, carries every unread change for the
signed-in member. It drives the badge, each row's unread pill in the chat
list, and the banner (sender + preview; a tap opens that room). A message in
the room on screen is read on arrival and never counts.

The inbox heals itself: a refused sign-in is retried (5s, doubling to 1
minute), and coming back from the background reconnects or re-pulls the
counts. Call `refresh()` yourself when a chat **push** arrives - the engine
only pushes to a member it sees no socket for, so the push is the proof the
badge is stale.

---

## 4. Modes, entry points and presentation

### 4.1 Two ways to start a chat

| Mode | "New chat" does | Use for |
|---|---|---|
| `VSChatMode.topics` *(default)* | The topics the host offers this user (by role, subject-less) → the topic's optional question → room | Apps with several subject-less chats (General, System issue, Forgot password) |
| `VSChatMode.direct` | Yes/No → room for `topic` straight away | One-tap support line, helpdesk, AI assistant |

```dart
const VSChatWidget();                                          // drill-down
const VSChatWidget(mode: VSChatMode.direct, topic: 'general'); // click to chat
```

**Two ways in, split by what each knows.** A chat about a **thing** - a
parcel, a payout, a promotion - starts from that thing's own chat icon
(`VSChatButton` / `VSChat.start(topic:, subjectId:)`), which knows its id: one
tap, the exact room. The main Chat page never asks the user to retype an id; it
lists **the user's rooms** and, under New chat, the **subject-less** topics the
host offers this user's roles. A topic may carry **one optional question**
("What happened?") - asked in a small sheet, the answer (or nothing) becomes the
room's first message, and the sheet's *Start chat* is the confirmation.

**One topic is not a choice.** If the host offers the user a single topic (for
example only General, which everyone has), *New chat* opens it directly - no
list. The list appears only when there are two or more; the package decides by
count alone, so it never needs to know which topic is the default.

### 4.2 What the widget shows

| `VSChatWidget` parameter | Default | Effect |
|---|---|---|
| `mode` | `topics` | See above |
| `topic`, `subjectId` | – | Required for `direct` (`subjectId` optional) |
| `showConversations` | `true` | Lists the user's rooms: newest first, pull to refresh, search appears after 6 rooms, a **New chat** button. `false` shows only the way to start one |
| `showAppBar` | `true` | `false` when you embed it under your own app bar or in a tab |
| `title` | the `title` text | App bar title |
| `presentation` | options default | Page or sheet for rooms opened from here |

### 4.3 Page or bottom sheet

```dart
VSChatOptions(..., presentation: VSChatPresentation.sheet, sheetInitialSize: 0.6)
VSChat.start(context, topic: 'package', subjectId: id,
             presentation: VSChatPresentation.sheet);   // per call
```

- **page:** full screen, with the platform back gesture.
- **sheet:** the room slides up over the current screen at `sheetInitialSize`
  of its height. Drag the handle **up** for full screen or **down** to close.
  This works well for a quick question about the row the user is looking at,
  without losing their place.

### 4.4 The Yes/No before a room opens

Opening a **new** room notifies every member, so `VSChat.start` asks first.
A room the user is **already in** opens straight away, with its history and
without a question: nobody new is told. The host decides which
(`POST /chat/channel-status` → `{channel_id, member}`), so the rule is the
same for every subject-keyed topic - a parcel, a payout, whatever comes next -
and the same on every surface (the web widget applies it too). A host without
that route simply always asks. Turn the question off with
`confirmStart: false`. Plug in your house dialog with `confirm:` (and your
error dialog with `notify:`):

```dart
confirm: (context, message) => showConfirmDialog(context: context, message: message, ...),
notify:  (context, message) async => showInfoDialog(context: context, message: message, ...),
```

`VSChat.reopen` never asks, because nobody new is notified.

---

## 5. Inside the room

| Feature | Notes |
|---|---|
| Live messages | Socket.IO. Messages appear as they are sent, with no refresh |
| Reconnect | Automatic. Every reconnect fetches a **fresh** token from the host (tokens are single-use) and re-joins the room |
| Text, emoji, copy, delete own message | Long-press a message |
| Time and ticks | Every bubble shows its time. An own message shows a clock while sending, **one tick** once sent, **two ticks** once any other member has read it - the same three states as the web widget |
| Photos, videos, files (multi-select) | Uploaded through the host; a ghost bubble shows progress |
| Voice notes | Hold to record, slide to cancel |
| Location | Sends the current position (see §8 for map thumbnails) |
| **Header tap → shared panel** | Telegram-style profile: big header with the room name and member count, then tabs **Media** (3-column grid, tap to view or play), **Files** (icon, size, date, tap to download) and **Members** (initials, role, a "You" chip) |
| Media button in the app bar | Opens the panel on the Media tab |
| "Load older" in Media/Files | Pages back through history; the room's list gains them too |
| Info button | Theme choice, cache/downloads cleanup |
| **Context card** | A strip under the app bar saying what this room is about, in the host's own words - see §5.1 |

Media and Files come from the history the room has loaded, so nothing is
fetched twice.

Attachment types (image, video, voice note, audio, file, location), the fields
each one needs, and what happens on tap and long press: see
[Attachments](attachments.md).

### 5.1 The context card

A room about *something* - a parcel, an order, a payout, a patient - shows that
something at the top of the room. The card is a standard contract, identical on
the mobile and web widgets. **The widget knows its shape and nothing of its
meaning**: the host writes every label, value and status; the widget only lays
them out and formats the two value kinds it is told about.

```jsonc
{
  "title":    "6B01259649",                               // required
  "subtitle": "Sokha · 012 345 678",                      // optional
  "mode":     "snapshot",                                 // snapshot (default) | minimal
  "status":   { "label": "In transit", "tone": "info" },  // tone: neutral|info|success|warning|danger
  "currency": "USD",                                      // fallback for money lines
  "lines": [                                              // ordered; the host's order is the reading order
    { "label": "COD",     "value": 12.50, "kind": "money", "currency": "USD" },
    { "label": "Booked",  "value": "2026-12-01", "kind": "date" },
    { "label": "Scanned", "value": "2026-12-13T10:00:00Z", "kind": "datetime" }
  ],
  "deeplink":   "dms://package/6B01259649",                // the live record, in the HOST's URL space
  "icon":       "package",                                // an opaque token the host resolves
  "updated_at": "2026-12-13T10:00:00Z"
}
```

Where the widget reads it from, in order: `context_card` on the session the host
returned, then `context_card` on the engine's `channel-details`, then any
`channel-changed` the host pushes while the room is open. A `card_mode` sent
beside the card at any of the three supplies the mode when the card names none.

| Field | Behaviour |
|---|---|
| `title` | The only required field. No title ⇒ no card |
| `status.tone` | A tone this build does not know draws as `neutral` |
| `lines[].kind` | `money` → `ChatFormat.formatMoney`, `date` → `formatDate`, `datetime` → `formatDateTime`, anything else → shown verbatim |
| `lines[].value` | For `money`, either a raw number or a string the host has already formatted - see below |
| `currency` | A currency CODE (`"USD"`, `"KHR"`), per line or card-level as the fallback. **With none, the amount prints bare** - the widget does not guess whose money it is |
| `deeplink` | Handed to `VSChatOptions.onDeeplink`. **No handler ⇒ no control is drawn** - the package has no idea what `dms://` means, and never follows it itself. Identify the record the way the RECEIVING APP looks it up, not the way your database does: a numeric primary key in the link is the commonest way to ship a card whose button opens nothing. **Omitting it for one subject kind and sending it for another is legitimate** - a host with more subject kinds than screens should leave it out where its app has nowhere honest to land, and the card simply draws no control |
| `icon` | Resolved by `VSChatOptions.cardIcon`. Unresolved ⇒ no icon, which is a perfectly good card |
| `mode` | `minimal` keeps **title + deeplink only** - for a tenant whose subject data must not sit at rest in chat-service. Read from the card, else from the channel's `card_mode`, else `snapshot`. Enforced **both on parse and at render**, so a stale full snapshot stored before a kind was tightened cannot leak its detail. An unrecognised mode is treated as `minimal`, since mode is a sensitivity flag |

An absent card, an unknown field, an unknown `kind` or `tone` and extra fields
all degrade quietly: this package ships inside apps released on their own
cadence, so an old build *will* meet newer engine data.

```dart
VSChat.init(VSChatOptions(
  api: apiDio,
  // The defaults are usually right; pass one only to change them.
  format: const ChatFormat(decimals: 2, symbols: {'CHF': 'Fr.'}),
  onDeeplink: (link) => MyRouter.open(link),            // the host's URL space
  cardIcon: (token, size) => MyCardArt.of(token, size), // the host's artwork
));
```

#### Money, dates and times

`money`, `date` and `datetime` go through `ChatFormat` - there is no format
literal anywhere in the widget.

- **A `money` value may arrive either way, and the widget handles both.** Given
  a raw number (`12.50`) it groups it and gives it the decimals its currency is
  written with (`KHR`, `VND`, `JPY` and friends are written whole). Given a
  string the host has already formatted, it prints that string as written.
  Which of the two a host sends is the host's decision, not the widget's: a
  host that formats money identically on its other surfaces will usually want
  its own strings here so the same figure reads the same everywhere, and one
  that does not will want the widget to do it from `currency`.
- The symbol comes from the `currency` CODE, from the line or the card. With
  **no currency the amount prints bare** - `1,234.50`, no symbol invented. A
  code with no known symbol prints as the code: `CHF 1,200.00`. `៛` and `₫`
  trail the amount; the rest lead.
- **A string that is already formatted is passed through unchanged** -
  `"$12.50"` stays `"$12.50"`. It is never re-parsed, so it can never collapse
  to `0.00`. That trap bites only at values ≥ 1,000, which is how it ships
  unnoticed; the same applies to any value no number can be read from.
- Dates render `YYYY-MM-DD` and datetimes `YYYY-MM-DD HH:MM` - digits and
  dashes, no month-name table, so the shape does not change with the language.
- Pass `ChatFormat(money: ..., date: ..., dateTime: ...)` to format the host's
  own way; `money` is handed the raw value and the currency code.

---

## 6. Theming

```dart
theme: ChatTheme.brand(const Color(0xFF0D6EFD)),   // one colour themes everything
theme: ChatTheme.neutral(),                         // the package default: slate #475569
theme: ChatTheme.houExpress(),                      // = brand(#EC1D27), for Hou Express
theme: ChatTheme.brand(c).copyWith(messageReceivedBackground: Colors.white),
```

**The default is `ChatTheme.neutral()`** - a brand-neutral slate that belongs to
nobody. A host that wants its own brand passes it in; the package ships no one
else's colours.

`ChatTheme` exposes about 40 colours: bubbles, input bar, recorder, audio
player and more. `brand()` derives a consistent set from one colour. Use
`copyWith` for anything else.

### 6.1 Who is speaking: name, avatar and role

A received message opens with its sender: an initial avatar and their name,
both in one colour, on the first bubble of a run. Your own messages carry
neither - the right-hand side already says whose they are.

When the member roster (§8) names a **role** for the sender (`role`, else
`user_class`), it shows as a chip beside the name and the colour is the
role's. A roster with no roles - friends chatting - shows no chip and gives
each person a colour of their own. Nothing to configure for either.

```dart
senderRoles: const ChatSenderRoles(                 // the default: show when known
  colors: {'driver': Color(0xFFB45309)},            // optional, keyed by the roster's value
),
senderRoles: const ChatSenderRoles.hidden(),        // never show a role
strings: {'en': {'role_admin': 'Staff'}, 'km': {'role_admin': '...'}},
```

The chip's text is the roster's value made readable (`operation_officer` →
"Operation officer") unless the host names it: a `role_<value>` entry in
`strings` (§7). The package names no role itself.

---

## 7. Text and languages

The package ships **English and Khmer** for every text it shows
(`lib/chat/services/chat_strings.dart`), so an app needs no copy of them.

- `language: () => 'km'` is read on every text, so a language switch applies
  on the next screen with no re-init.
- Override any text per language:

```dart
strings: const {
  'en': {'title': 'Support', 'newChat': 'Ask us'},
  'km': {'title': 'ជំនួយ'},
},
```

- Topic names and their optional questions come from the host, so adding a
  topic needs no app release.

Your own code can read any text with `VSChat.t('key')`.

---

## 8. The host API contract

All routes are relative to your `api` Dio's base URL (DMS:
`{host}/api/driver/v2`, `{host}/api/merchant/v2`) and are called with the
user's login. Responses use the envelope `{status: 'OK', data}` or
`{status: 'Error', error_message}`. Rename any route with
`endpoints: VSChatEndpoints(...)`.

| Route | Request | `data` | Notes |
|---|---|---|---|
| `POST /chat/topics` | – | `[{topic, name, detail_prompt?}]` | The subject-less topics offered to this user's roles; `detail_prompt` = the optional question |
| `POST /chat/open-channel` | `{topic, subject_id?, detail?}` | **session** | Resolves members, notifies the ones new to the room; `detail` is posted as the user's first message and quoted in the alert (and then notifies the whole room) |
| `POST /chat/open-conversation` | `{channel_id}` | **session** | Member-only; also used for every reconnect token |
| `POST /chat/channel-status` | `{topic, subject_id?}` | `{channel_id, member}` | Asked before `open-channel`: `member: true` → the room opens with no Yes/No (nobody new is told). *Optional*: without it the question is always asked |
| `POST /chat/conversations` | – | `[{channel_id, name, channel_type, context, last_opened_at}]` | `context` values become the row's subtitle |
| `POST /chat/members` | `{channel_id}` | `[{user_code, user_class}]` or `[{official_code, name, role}]` | Member-only |
| `POST /chat/resource` | multipart `{channel_id, file}` | `{object:{full_path,…}, file}` | Stores as the **caller**; never trusts a client user id |
| `GET /chat/resource/{full_path}` | – | file bytes | Member-only proxy (uploads need the storage secret). This route serves EVERY attachment the user views, whichever surface sent it: a message's stored URL was minted by the *sender's* surface (another app class, the web widget), so on ingest the widget rebases each attachment onto this route via the storage `full_path` (the URL tail after `/resource/`, or `object.full_path`) — `ChatConfig.rebaseAttachments` |
| `GET /chat/location/get-thumbnail?lat&lon` | – | PNG | *Optional.* Without it, location messages show a placeholder |

**Session** = `{base_url, api_key, channel_id, user_id, token, name?, members?,
context_card?}`.
`base_url` and `api_key` are chat-service's public socket address and app key.
`token` is a one-time socket token for `user_id`. If `members` is included,
the Members tab uses it without an extra call. `context_card` is the §5.1 card
and shows the moment the room opens, before the socket answers; the engine's
own stored copy replaces it as soon as `channel-details` comes back.

**Rules every host must keep:**
1. Take the user **only** from the login token. Ignore any user id in a request.
2. Check membership on `open-conversation`, `members` and `resource`.
3. Keep the chat-service secret on the server.
4. A room id must never be shared by accident: include the topic in the id,
   and never leave its tail empty.

---

## 9. AI assistants

Nothing special is needed. An assistant is **a member of a room**:

1. Give it a topic on the host (for example `assistant`) whose member rules
   add a bot user.
2. Open it from the app like any chat, for example
   `const VSChatWidget(mode: VSChatMode.direct, topic: 'assistant')`.
3. A server-side worker listens for new messages in those rooms and replies
   as the bot, through chat-service's server API. Its answers arrive in the
   app over the socket like anyone else's, including attachments.

Because the package renders whatever the room contains, adding an assistant
needs no app release.

---

## 10. Lower-level use (without the facade)

`VSChat` is a thin layer over `ChatPage` + `ChatConfig`. Hosts that follow the
package's original contract (`/chat/sign-jwt` + `/chat/create-channel`) can
still build a `ChatConfig` with a `channelType` and no `session`. The service
then signs a token and creates the channel itself. `ChatConfig.session`,
`tokenProvider`, `requestHeaders` and `membersProvider` are the seams
`VSChat` uses.

---

## 11. Troubleshooting

| Symptom | Cause |
|---|---|
| `Call VSChat.init() first.` | `VSChat.init` did not run before the first chat screen |
| Room opens, no history, no live messages | The socket was refused: the token was already spent, or `base_url`/`api_key` is wrong. Check the host's session |
| Images/voice notes do not load | `GET /chat/resource/{path}` refused. Check the user is a member, and that `requestHeaders` carries everything your API middleware needs (e.g. `X-App-Version`) |
| "Could not open the chat" | The host returned an error; its `error_message` is shown as is |
| Yes/No is asked again for a room the user is already in | The host has no `/chat/channel-status` route (or it errors), so the widget cannot tell a reopen from a first open and asks to be safe |
| Members tab empty | The host has no `/chat/members` route and the session carried no `members` |
| Location shows a placeholder | The host has no `/chat/location/get-thumbnail` |

---

## 12. Visitor mode: a public app with no backend

"Chat with us" in an app (or a partner's app) that has **no backend of its
own**. The package talks to chat-service directly, with the app's
**publishable key** - a key that is safe to ship, because it opens only the
visitor routes. Who answers is the chat owner's business: chat-service tells
their backend (DMS) who wrote, and that backend seats its Customer Service by
its own configuration. The app needs none of that.

```dart
final prefs = await SharedPreferences.getInstance();
VSChat.init(VSChatOptions.visitor(
  baseUrl: 'https://chat.example.com',      // chat-service
  key: 'pk_…',                              // from DMS: Chat Topics -> Website Chat
  storage: SharedPreferencesAdapter(prefs), // REQUIRED in practice: see below
  theme: ChatTheme.brand(const Color(0xFFEC1D27)),
));

const VSChatWidget();                        // the Chat page, as always
```

**What the visitor sees.** *New chat* shows the topic buttons the chat owner
configured (or none: then it goes straight to the default topic), then one
question - *How can we help?* - whose answer is the visitor's first message.
That *Start chat* is the deliberate start: no room exists, and nobody is
alerted, until it is tapped. There is no Yes/No. The visitor's rooms, one per
topic, are the conversation list. The composer is **text only**: a visitor
has no host to upload through, so photos, files, voice and location are
hidden (`ChatConfig.attachmentsEnabled`). The Members tab is empty.

**The widget is passive about identity.** It never asks for a name, phone or
email. Your app decides whether, when and what to ask - a form before the
chat, a sign-in, a checkout - and hands it over:

```dart
await VSChat.identify(name: 'Dara', phone: '012 345 678');   // or email:
```

Any time: before the first chat (kept and sent with it) or during one. The
responders then see *"Customer Inquiry · Dara (012 345 678)"* instead of
*"Website visitor"*. These are labels, never identity: they open nothing that
belongs to anyone else.

**The visitor is the id + secret in `storage`.** chat-service issues them
once, on the first chat, and every later call proves them. A `MemoryStorage`
forgets them on restart, which makes every launch a new visitor - so give
visitor mode a persistent adapter. A wiped app is a new visitor by design.
`VSChat.visitorId` reads the id; `VSChat.forgetVisitor()` starts over.

| Call in visitor mode | Does |
|---|---|
| `VSChat.topics()` | `GET /visitor/config`: the configured topic buttons, or the default topic |
| `VSChat.start(context, topic:, detail:)` | `POST /visitor/start` (first time) or `/resume` with `topic`: the room for that topic, created on first use; `detail` is the first message |
| `VSChat.conversations()` | `POST /visitor/resume`: the visitor's rooms |
| `VSChat.reopen(context, channelId)` | the room's topic is in its id (`visitor_<id>_<topic>`) → `/resume` |
| reconnect token | `/resume` with the room's topic |
| `VSChat.identify(...)` | `POST /visitor/identify` |

Errors read as chat-service returns them. A visitor chat-service no longer
knows (its record gone, key rotated away) is silently started over as a new
one. Rate limits apply per device address (starts: 5 a minute).

Known limit: a visitor's room shows the responders by chat id (`admin-2748`),
because chat-service lists no members to end users and does not yet send the
author's display name with messages.

The example app in `example/` is exactly this: run it with
`--dart-define=CHAT_BASE=… --dart-define=CHAT_KEY=pk_…`. Against a local
chat-service the app's visitor settings need *Allow mobile apps* (a phone
sends no `Origin`).
