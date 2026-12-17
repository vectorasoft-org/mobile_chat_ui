import 'package:flutter/material.dart';

import '../config/chat_format.dart';
import '../context_card.dart';
import '../services/chat_localizations.dart';

/// The context card as it reads IN THE ROOM: a strip under the app bar saying
/// what this conversation is about, in the host's own words.
///
/// Every string here comes from the card or from the package's own texts; the
/// widget contributes no vocabulary of its own. `money` and `date` lines go
/// through [ChatFormat], never through a literal, so a grouped amount can
/// never collapse into `0.00`.
///
/// Text wraps rather than scales: Khmer runs tall as well as wide, so a long
/// label grows the row instead of being squeezed into an unreadable line.
class ChatContextCardView extends StatefulWidget {
  const ChatContextCardView({
    super.key,
    required this.card,
    required this.format,
    required this.accent,
    this.onDeeplink,
    this.iconBuilder,
  });

  final ChatContextCard card;
  final ChatFormat format;

  /// The room's accent, for the icon tint and the open-in control.
  final Color accent;

  /// Opens the card's host-space deeplink. Null - no handler - draws no
  /// control: the package has no idea what `dms://...` means.
  final Future<void> Function(String deeplink)? onDeeplink;

  /// Resolves the card's opaque `icon` token to a picture. Unresolved, the
  /// card simply has no icon.
  final Widget? Function(String token, double size)? iconBuilder;

  @override
  State<ChatContextCardView> createState() => _ChatContextCardViewState();
}

class _ChatContextCardViewState extends State<ChatContextCardView> {
  /// The lines start open - they are the reason the card exists - and the
  /// header folds them away for someone who wants the messages back.
  bool _open = true;

  static const _ink = Color(0xFF1F2937);
  static const _muted = Color(0xFF6B7280);
  static const _hairline = Color(0xFFE5E7EB);

  /// Chip colours per tone: a pale fill with its own ink, so a tone reads at a
  /// glance without competing with the room's accent.
  static const Map<ChatCardTone, (Color, Color)> _tones = {
    ChatCardTone.neutral: (Color(0xFFF3F4F6), Color(0xFF4B5563)),
    ChatCardTone.info: (Color(0xFFE8F1FE), Color(0xFF1D4ED8)),
    ChatCardTone.success: (Color(0xFFE7F6EC), Color(0xFF15803D)),
    ChatCardTone.warning: (Color(0xFFFEF3DC), Color(0xFF9A6200)),
    ChatCardTone.danger: (Color(0xFFFDEAEA), Color(0xFFB42318)),
  };

  /// Is this card limited to its title and deeplink? Checked HERE as well as
  /// at parse time, per the contract: a stale full snapshot, stored before the
  /// kind was tightened, must not leak its detail at render either.
  bool get _minimal => widget.card.mode == ChatCardMode.minimal;

  String _valueOf(ChatContextCardLine line) => switch (line.kind) {
    ChatCardLineKind.money => widget.format.formatMoney(
      line.value,
      currency: widget.card.currencyFor(line),
    ),
    ChatCardLineKind.date => widget.format.formatDate(line.value),
    ChatCardLineKind.datetime => widget.format.formatDateTime(line.value),
    ChatCardLineKind.text => line.value,
  };

  Future<void> _follow() async {
    final link = widget.card.deeplink;
    final handler = widget.onDeeplink;
    if (link == null || handler == null) return;
    await handler(link);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final canFold =
        !_minimal && (card.lines.isNotEmpty || card.updatedAt != null);
    final showLink = card.deeplink != null && widget.onDeeplink != null;

    // A card that FLOATS above the conversation rather than a strip bolted to
    // its top: inset from the edges, rounded, a fine all-round line, and two
    // soft shadows (a tight contact one and a wide ambient one) for a slight
    // lift. The bottom margin is the room the shadow falls in - the message
    // list is drawn after this and would paint over a shadow cast onto it.
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _hairline),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 12,
            spreadRadius: -2,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: canFold ? () => setState(() => _open = !_open) : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_icon(card) case final icon?) ...[
                    icon,
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: _headerText(card)),
                  if (_minimal ? null : card.status case final status?) ...[
                    const SizedBox(width: 8),
                    _chip(status),
                  ],
                  if (showLink)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      tooltip: ChatLocalizations.text(context, 'cardOpen'),
                      icon: Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: widget.accent,
                      ),
                      onPressed: _follow,
                    ),
                  if (canFold)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, left: 2),
                      child: Icon(
                        _open
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: _muted,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (canFold && _open) _body(card),
        ],
      ),
    );
  }

  Widget _headerText(ChatContextCard card) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        card.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 15,
          height: 1.35,
          fontWeight: FontWeight.normal,
          color: _ink,
        ),
      ),
      if (_minimal ? null : card.subtitle case final sub?)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, height: 1.4, color: _muted),
          ),
        ),
    ],
  );

  Widget _body(ChatContextCard card) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1, thickness: 1, color: _hairline),
        for (final line in card.lines)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Fixed shares, so the value is always flush right and a long
                // label (Khmer runs wide) wraps inside its own column instead
                // of pushing the value off the row.
                if (line.label.isNotEmpty) ...[
                  Expanded(
                    flex: 5,
                    child: Text(
                      line.label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: _muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  flex: line.label.isEmpty ? 1 : 4,
                  child: Text(
                    _valueOf(line),
                    textAlign: line.label.isEmpty
                        ? TextAlign.start
                        : TextAlign.end,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      fontWeight: FontWeight.normal,
                      color: _ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (card.updatedAt case final at?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              ChatLocalizations.text(
                context,
                'cardUpdated',
              ).replaceAll(
                '{at}',
                widget.format.formatDate(at.toLocal().toIso8601String()),
              ),
              style: const TextStyle(fontSize: 11, height: 1.4, color: _muted),
            ),
          ),
      ],
    ),
  );

  Widget _chip(ChatContextCardStatus status) {
    final (fill, ink) = _tones[status.tone] ?? _tones[ChatCardTone.neutral]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.35,
          fontWeight: FontWeight.normal,
          color: ink,
        ),
      ),
    );
  }

  Widget? _icon(ChatContextCard card) {
    final token = card.icon;
    final build = widget.iconBuilder;
    if (token == null || build == null) return null;
    final art = build(token, 28);
    if (art == null) return null;
    return SizedBox(width: 28, height: 28, child: Center(child: art));
  }
}
