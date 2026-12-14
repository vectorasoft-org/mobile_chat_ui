/// The context card - the standard contract for "what this room is about".
///
/// The host supplies it, chat-service stores it verbatim and echoes it, and
/// both widgets render it the same way IN THE ROOM. The widget is advanced
/// about shape and blind to meaning: it knows a card has a title, some labelled
/// lines and maybe a status, and it knows nothing about what a parcel, a payout
/// or a patient is. Every word on screen is the host's.
library;

/// How much of the card there is to show.
///
/// A `snapshot` copies subject data into chat-service's storage; for a tenant
/// whose subject data is regulated that is a second system holding it at rest,
/// so such a kind runs `minimal` instead - the title and the deeplink only,
/// and the live record is dereferenced behind the host's own auth on open.
enum ChatCardMode {
  /// The full card (the default).
  snapshot,

  /// Title + deeplink only; everything else is dropped, even if present.
  minimal,
}

/// The tone a status chip is drawn in. Opaque to meaning: the host says which
/// one, the widget only picks a colour.
enum ChatCardTone { neutral, info, success, warning, danger }

/// What a line's value IS, so it can be formatted the one right way.
enum ChatCardLineKind {
  /// Shown exactly as the host wrote it.
  text,

  /// A RAW NUMBER, through [ChatFormat.formatMoney].
  money,

  /// Through [ChatFormat.formatDate].
  date,

  /// Through [ChatFormat.formatDateTime].
  datetime,
}

/// The short state chip: `{label, tone}`.
class ChatContextCardStatus {
  const ChatContextCardStatus({required this.label, this.tone = ChatCardTone.neutral});

  final String label;
  final ChatCardTone tone;

  /// Null when there is no label to show - a toneless, labelless status is
  /// nothing to draw.
  static ChatContextCardStatus? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final label = raw['label']?.toString().trim() ?? '';
    if (label.isEmpty) return null;
    return ChatContextCardStatus(label: label, tone: parseTone(raw['tone']));
  }

  /// A tone this build does not know falls back to [ChatCardTone.neutral], so
  /// a card from a newer engine still draws its chip.
  static ChatCardTone parseTone(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case 'info':
        return ChatCardTone.info;
      case 'success':
        return ChatCardTone.success;
      case 'warning':
        return ChatCardTone.warning;
      case 'danger':
        return ChatCardTone.danger;
      default:
        return ChatCardTone.neutral;
    }
  }
}

/// One `{label, value, kind, currency?}` row, in the order the host sent it.
class ChatContextCardLine {
  const ChatContextCardLine({
    required this.label,
    required this.value,
    this.kind = ChatCardLineKind.text,
    this.currency,
  });

  final String label;

  /// The host's raw value, unformatted - for a `money` line, a bare number.
  /// The widget asks [ChatFormat] what to draw.
  final String value;
  final ChatCardLineKind kind;

  /// The currency CODE for a `money` line ("USD", "KHR"), when the host named
  /// one here. The card's own `currency` stands in when this is null; with
  /// neither, the amount prints bare.
  final String? currency;

  /// Null when there is no value - a labelled blank says nothing.
  static ChatContextCardLine? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['value']?.toString().trim() ?? '';
    if (value.isEmpty) return null;
    final currency = raw['currency']?.toString().trim();
    return ChatContextCardLine(
      label: raw['label']?.toString().trim() ?? '',
      value: value,
      kind: parseKind(raw['kind']),
      currency: currency == null || currency.isEmpty ? null : currency,
    );
  }

  /// A kind this build does not know is shown as plain [ChatCardLineKind.text]
  /// - the host's own words, which is never wrong, only unformatted.
  static ChatCardLineKind parseKind(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case 'money':
        return ChatCardLineKind.money;
      case 'date':
        return ChatCardLineKind.date;
      case 'datetime':
        return ChatCardLineKind.datetime;
      default:
        return ChatCardLineKind.text;
    }
  }
}

/// A room's context card.
class ChatContextCard {
  const ChatContextCard({
    required this.title,
    this.subtitle,
    this.status,
    this.lines = const [],
    this.deeplink,
    this.icon,
    this.updatedAt,
    this.mode = ChatCardMode.snapshot,
    this.currency,
  });

  /// The one required field.
  final String title;
  final String? subtitle;
  final ChatContextCardStatus? status;

  /// Ordered; the host's order is the reading order.
  final List<ChatContextCardLine> lines;

  /// The live record, in the HOST's own URL space (`dms://package/718421`).
  /// The package never resolves it: it hands it to `VSChatOptions.onDeeplink`,
  /// and without a handler the card simply shows no way through.
  final String? deeplink;

  /// An opaque token for a picture ("package"). The host resolves it through
  /// `VSChatOptions.cardIcon`; unresolved, the card draws no icon.
  final String? icon;

  /// When the host last refreshed the snapshot.
  final DateTime? updatedAt;

  final ChatCardMode mode;

  /// The card-level currency CODE, the fallback for any `money` line that
  /// names none of its own. Null, and such a line prints bare.
  final String? currency;

  /// The currency that applies to [line]: its own first, then the card's.
  String? currencyFor(ChatContextCardLine line) => line.currency ?? currency;

  /// Whether there is anything beyond the title worth drawing a body for.
  bool get hasDetail =>
      (subtitle != null && subtitle!.isNotEmpty) ||
      status != null ||
      lines.isNotEmpty;

  /// Read a card off the wire. Returns null for an absent card, for anything
  /// that is not an object, and for one with no title - the single field the
  /// contract requires. Fields this build does not know are ignored, so a card
  /// from a newer engine still renders everything this build understands.
  ///
  /// [channelMode] is the mode the CHANNEL declares (its kind's `card_mode`),
  /// used when the card itself names none. The card wins, then the channel,
  /// then [ChatCardMode.snapshot].
  ///
  /// [ChatCardMode.minimal] is applied HERE as well as at render: the extra
  /// fields are dropped on the way in, so a stale full snapshot stored before
  /// a kind was tightened cannot leak detail through this object, and no other
  /// reader of it can either.
  static ChatContextCard? tryParse(Object? raw, {ChatCardMode? channelMode}) {
    if (raw is! Map) return null;
    final title = raw['title']?.toString().trim() ?? '';
    if (title.isEmpty) return null;

    final mode = raw['mode'] == null
        ? (channelMode ?? ChatCardMode.snapshot)
        : parseMode(raw['mode']);
    final deeplink = raw['deeplink']?.toString().trim();
    if (mode == ChatCardMode.minimal) {
      return ChatContextCard(
        title: title,
        deeplink: deeplink == null || deeplink.isEmpty ? null : deeplink,
        mode: mode,
      );
    }

    final subtitle = raw['subtitle']?.toString().trim();
    final icon = raw['icon']?.toString().trim();
    final currency = raw['currency']?.toString().trim();
    final rawLines = raw['lines'];
    return ChatContextCard(
      title: title,
      subtitle: subtitle == null || subtitle.isEmpty ? null : subtitle,
      status: ChatContextCardStatus.tryParse(raw['status']),
      lines: [
        for (final l in rawLines is List ? rawLines : const [])
          ?ChatContextCardLine.tryParse(l),
      ],
      deeplink: deeplink == null || deeplink.isEmpty ? null : deeplink,
      icon: icon == null || icon.isEmpty ? null : icon,
      updatedAt: DateTime.tryParse(raw['updated_at']?.toString() ?? ''),
      mode: mode,
      currency: currency == null || currency.isEmpty ? null : currency,
    );
  }

  /// An absent or empty mode is [ChatCardMode.snapshot] - the contract's
  /// default.
  ///
  /// A mode this build does not recognise falls back to
  /// [ChatCardMode.minimal], NOT to snapshot: mode is a sensitivity flag, and
  /// a future mode an old build cannot read is far likelier to withhold more
  /// than snapshot does than less. Showing the title and the deeplink is
  /// always safe; the deeplink reaches the live record either way.
  static ChatCardMode parseMode(Object? raw) {
    final v = raw?.toString().trim().toLowerCase();
    if (v == null || v.isEmpty || v == 'snapshot') return ChatCardMode.snapshot;
    return ChatCardMode.minimal;
  }
}
