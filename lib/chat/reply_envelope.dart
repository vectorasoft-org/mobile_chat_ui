import 'dart:convert';

/// A message's reply target, as the web widget encodes it: `{ id, who, text }`.
///
/// THIS IS THE FLUTTER TWIN of the web widget's `splitReply` (chat-widget
/// `vschat.js`) and the chat-service helper (`src/utils/replyEnvelope.ts`).
/// Keep the three in step; the reply shape is frozen as { id, who, text }.
class ReplyRef {
  final String id;
  final String? who;
  final String? text;

  const ReplyRef({required this.id, this.who, this.text});

  /// Build from an arbitrary decoded value; null unless it carries a real id.
  static ReplyRef? fromAny(dynamic j) {
    if (j is Map && j['id'] is String && (j['id'] as String).isNotEmpty) {
      return ReplyRef(
        id: j['id'] as String,
        who: j['who'] is String ? j['who'] as String : null,
        text: j['text'] is String ? j['text'] as String : null,
      );
    }
    return null;
  }
}

const String _replyPrefix = 'vschat-reply:';

/// Split a stored/wire text into its reply header (if any) and the clean body.
/// Mirrors the web widget exactly: the header is a single line
/// `vschat-reply:{json}` followed by `\n` and the real text.
({ReplyRef? reply, String text}) splitReply(String? raw) {
  final t0 = raw ?? '';
  if (!t0.startsWith(_replyPrefix)) return (reply: null, text: t0);
  final nl = t0.indexOf('\n');
  final head =
      nl < 0 ? t0.substring(_replyPrefix.length) : t0.substring(_replyPrefix.length, nl);
  try {
    final ref = ReplyRef.fromAny(jsonDecode(head));
    if (ref == null) return (reply: null, text: t0);
    return (reply: ref, text: nl < 0 ? '' : t0.substring(nl + 1));
  } catch (_) {
    // Not our envelope after all - leave the text untouched.
    return (reply: null, text: t0);
  }
}

/// Resolve a message's reply + clean display text, tolerant of BOTH wire shapes:
///  - server-stripped: `text` is already clean and the reply rides as
///    `metadata.reply` (prefer this);
///  - raw: the `vschat-reply:` header is still glued onto `text` (fall back to
///    splitting it).
/// This makes the app correct whether or not the chat-service display strip is
/// deployed, so the server side can be reverted on any timeline.
({ReplyRef? reply, String text}) resolveReply(
  String? text,
  Map<String, dynamic>? metadata,
) {
  final metaRef = ReplyRef.fromAny(metadata?['reply']);
  if (metaRef != null) return (reply: metaRef, text: text ?? '');
  return splitReply(text);
}
