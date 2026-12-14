## 0.6.0

* **In-room context card** — the standard `§2.2` contract, rendered as a strip
  under the app bar: `title` (required), `subtitle`, `status {label, tone}`,
  ordered `lines[] {label, value, kind, currency?}`, `deeplink`, `icon`,
  `updated_at`, `mode`. Mobile had no in-room card at all before; the same
  contract renders on the web widget, so one card reads alike on both surfaces.
  Read from `context_card` on the host's session, then the engine's
  `channel-details`, then any `channel-changed` pushed while the room is open.
* `ChatFormat` — the one money/date path, so no widget spells a format literal.
  A `money` value is accepted either as a raw number — grouped and given the
  decimals its `currency` code is written with (KHR, VND, JPY and friends are
  written whole), the symbol coming from that code, and **with no currency the
  amount printing bare** — or as a string the host has already formatted, which
  prints as written. Which to send is the host's call. An already-formatted
  string is never re-parsed, so it cannot collapse to `0.00` — the trap that
  bites only at values >= 1,000, which is how it ships unnoticed.
  `kind: date` -> `YYYY-MM-DD`, `kind: datetime` -> `YYYY-MM-DD HH:MM`; digits
  and dashes only, so neither changes shape with the language. Hosts override
  with `ChatFormat(money:, date:, dateTime:, symbols:, decimals:)`.
* Card modes: `snapshot` (default) and `minimal` (`title` + `deeplink` only,
  for a tenant whose subject data must not sit at rest in chat-service). Read
  from the card, else the channel's `card_mode`, else `snapshot`; enforced on
  parse AND at render, so a stale full snapshot stored before a kind was
  tightened cannot leak its detail. An unrecognised mode is treated as
  `minimal`, since mode is a sensitivity flag.
* Forward compatibility throughout: no card -> no strip; no `title` -> no card;
  unknown `kind` -> plain text; unknown `tone` -> neutral; unknown fields
  ignored; a valueless line or labelless status dropped. This package ships
  inside apps released on their own cadence, so an old build will meet newer
  engine data.
* `VSChatOptions.onDeeplink` — the card's `deeplink` is host-space, untrusted
  data. The package never interprets or follows it: with no handler the card
  draws no control at all.
* `VSChatOptions.cardIcon` — resolves the card's opaque `icon` token to
  artwork; unresolved, the card simply draws no icon.
* `ChatService.getChannelDetails()` returns the room's name and card in ONE
  round trip, where the name alone used to cost one. Ships with a default body,
  so no existing implementer breaks.
* **The default theme is now `ChatTheme.neutral()`** (slate `#475569`), not
  `ChatTheme.houExpress()`: the package ships no one else's brand.
  `houExpress()` is unchanged and still available to ask for by name, and
  `ChatTheme.red()` is the in-room picker's red accent under a name that
  carries no business. A stored theme value the picker does not offer now
  leaves the host's own theme standing instead of silently going red.
* Removed the dead `PackageChannelType {type: 'package', package_id}`.
* New strings: `cardOpen`, `cardUpdated` (en + km).

Everything above is additive to the host-facing API except the
`PackageChannelType` removal and the default-theme change; neither affects
`hou-merchant` or `hou-driver`, which pass a theme explicitly and never
referenced that type.

## 0.5.0

* Conversation-list filter redesign (twin of the web widget `vschat.js`,
  "Option A"): the horizontal pill strip is replaced by one **Channels**
  dropdown (All channels + every channel present, each with its room count)
  and, when anything is unread, a global **Unread · N** toggle keyed on the
  inbox total — so the bar scales to any number of channels and a scoped
  default never hides unread elsewhere.
* `VSChatOptions.defaultChannel`: the filter the list opens on, resolved ONCE
  per session, matched by topic code / `channel_type` (language-proof) or
  display name; the user's later choice then persists. Same option, same name
  as the web widget's `cfg.defaultChannel`. Apps leave it unset (all channels).
* Typography labels in the appearance picker (System / Rounded / Serif / Mono)
  are no longer transliterated into Khmer — they read cleaner left in Latin.
* New strings: `channels`, `allChannels` (en + km).

## 0.4.0

* Conversation list redesign (twin of the web widget `vschat.js`): one flat
  column sorted by last activity (newest first), replacing the collapsing
  topic groups.
* Horizontal topic filter chips, ordered by the topic's `sort_order`, then
  **All**, then **Unread**.
* `VSChatInbox.lastAt` captures `last_message_at` from the inbox socket, so a
  new message floats its room to the top and un-archives it live.
* Host-policy filters (no behaviour for a host that sends neither field):
  auto-archive by the row's `auto_archive_days` (idle and not unread), and
  resolve by `resolved_at` (a later message reopens it).
* `VSChatOptions.canResolve` + `VSChat.resolve()` + the per-row "Done" action,
  for a staff/CS host; off by default.
* New strings: `all`, `unread`, `markDone`, `markedDone` (en + km).

## 0.0.1

* TODO: Describe initial release.
