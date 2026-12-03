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
