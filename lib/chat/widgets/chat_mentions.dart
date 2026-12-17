import 'package:flutter/material.dart';
import '../config/chat_theme_provider.dart';
import '../models.dart';

/// @-mentions, the same contract as the web widget: a mention is plain
/// `@Display Name` IN THE TEXT, so it survives history, search, the inbox
/// preview and every other surface. Nothing extra is sent; the chip in a
/// bubble is found by matching the text back against the room's roster, so an
/// `@` that names nobody stays plain.

/// The name a mention is written with - the one the Members tab shows.
String mentionName(ChatMember m) {
  final n = (m.name ?? '').trim();
  if (n.isNotEmpty) return n;
  return (m.code ?? '').trim();
}

bool _isMe(ChatMember m, String? selfCode) =>
    selfCode != null &&
    selfCode.isNotEmpty &&
    (m.id == selfCode || m.code == selfCode);

/// The runs of [text], with each `@Name` that matches a roster member styled
/// as a mention. Longest name first, so `@Sam Sethy` wins over `@Sam`; an `@`
/// that follows a word character is left alone, which keeps an email address
/// out of it. [color] tints a mention; [underline] marks it on an own bubble,
/// where the text colour is already the contrast colour.
List<InlineSpan> mentionSpans(
  String text,
  List<ChatMember> roster, {
  required Color color,
  String? selfCode,
  bool underline = false,
}) {
  if (roster.isEmpty || !text.contains('@')) return [TextSpan(text: text)];
  final byName = <String, ChatMember>{
    for (final m in roster)
      if (mentionName(m).isNotEmpty) mentionName(m): m,
  };
  if (byName.isEmpty) return [TextSpan(text: text)];
  final names = byName.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final re = RegExp(
    '(^|[^\\w])@(${names.map(RegExp.escape).join('|')})(?!\\w)',
  );

  final out = <InlineSpan>[];
  var at = 0;
  for (final m in re.allMatches(text)) {
    final start = m.start + m.group(1)!.length;
    if (start > at) out.add(TextSpan(text: text.substring(at, start)));
    final name = m.group(2)!;
    final you = _isMe(byName[name]!, selfCode);
    // No bold: the chat's weights are pinned to normal on purpose (a bold face
    // misrenders Khmer), so a mention is marked by colour alone.
    out.add(
      TextSpan(
        text: '@$name',
        style: TextStyle(
          color: color,
          decoration: underline ? TextDecoration.underline : null,
          decorationColor: color,
          backgroundColor: you ? color.withValues(alpha: 0.16) : null,
        ),
      ),
    );
    at = m.end;
  }
  if (at < text.length) out.add(TextSpan(text: text.substring(at)));
  return out;
}

/// The `@query` being typed at the caret: where it starts, where the caret is
/// and what has been typed since the `@`. Null when the caret is not in one.
class MentionToken {
  final String query;
  final int from;
  final int to;
  const MentionToken(this.query, this.from, this.to);

  static final _re = RegExp(r'(^|[^\w@])@([^\s@]{0,32})$');

  static MentionToken? at(TextEditingValue v) {
    final caret = v.selection.baseOffset;
    if (caret < 0 || caret > v.text.length) return null;
    final m = _re.firstMatch(v.text.substring(0, caret));
    if (m == null) return null;
    final q = m.group(2)!;
    return MentionToken(q, caret - q.length - 1, caret);
  }
}

/// Roster members matching [token], never the reader, at most [max].
List<ChatMember> mentionMatches(
  List<ChatMember> roster,
  MentionToken token, {
  String? selfCode,
  int max = 8,
}) {
  final q = token.query.toLowerCase();
  return roster
      .where((m) => !_isMe(m, selfCode))
      .where((m) {
        final n = mentionName(m);
        return n.isNotEmpty && (q.isEmpty || n.toLowerCase().contains(q));
      })
      .take(max)
      .toList();
}

/// Puts `@Name ` where [token] was typed and leaves the caret after it.
TextEditingValue applyMention(
  TextEditingValue v,
  MentionToken token,
  ChatMember member,
) {
  final ins = '@${mentionName(member)} ';
  return TextEditingValue(
    text: v.text.replaceRange(token.from, token.to, ins),
    selection: TextSelection.collapsed(offset: token.from + ins.length),
  );
}

/// The picker above the composer. Tapping a row picks that member.
class ChatMentionPicker extends StatelessWidget {
  final List<ChatMember> members;
  final ValueChanged<ChatMember> onPick;

  const ChatMentionPicker({
    super.key,
    required this.members,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeProvider.of(context);
    return Material(
      color: theme.inputBarBackground,
      elevation: 3,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: ListView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
          itemCount: members.length,
          itemBuilder: (context, i) {
            final m = members[i];
            final name = mentionName(m);
            final role = (m.role ?? '').trim();
            return InkWell(
              onTap: () => onPick(m),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: theme.primaryColor,
                      child: Text(
                        String.fromCharCode(name.runes.first).toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                    if (role.isNotEmpty)
                      Text(
                        role,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.messageTimestamp,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
