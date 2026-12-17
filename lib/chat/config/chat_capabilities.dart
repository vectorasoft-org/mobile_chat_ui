import 'package:flutter/foundation.dart';

/// What the app's PLAN allows - the server's `capabilities` object (chat-service
/// capabilities/types.ts), received at handshake. The server is the authority
/// (every capability is also enforced there, fail closed); this only decides
/// what the UI OFFERS, so one app binary serves every tier.
///
/// Two rules, one per situation:
///  * No object received yet, or a server that predates plans: [legacy] -
///    today's behaviour, everything on. Nothing regresses against an old server.
///  * An object IS received: every key it lacks is OFF / zero. A newer server's
///    unknown keys are ignored, so an older app never offers what it can't draw.
@immutable
class ChatCapabilities {
  final String plan;

  // features
  final bool attachments;
  final bool dragDrop;
  final bool voiceMessages;
  final bool location;
  final bool reactions;
  final bool mention;
  final bool pin;
  final bool photoEdit;
  final bool editDelete;
  final bool search;
  final bool topics;
  final bool membersTab;
  final bool userCreatedChannels;
  final bool typing;
  final bool readReceipts;
  final bool presence;

  // appearance customization - the "feature axis of offer". The CAPABILITY
  // (may this app's users restyle their chat) is sold per plan; the CHOICE
  // itself lives on the device (see ChatAppearance), never on the server.
  final bool customBackground;
  final bool bubbleStyle;
  final bool customFont;

  /// Topic names the backend wants kept OUT of the inbox filter chips (by role
  /// / plan). The conversations themselves are untouched — they still appear
  /// under "All"; only the dedicated filter chip is hidden. Matched against a
  /// room's stable topic code (preferred, language-proof) or its display name,
  /// case-insensitively.
  final List<String> hiddenTopics;

  // limits (0 = unlimited where noted)
  final int maxRespondents;
  final int historyDays;
  final int messageMaxLen;
  final int fileMaxMb;
  final int ratePerMin;

  const ChatCapabilities({
    this.plan = 'legacy',
    this.attachments = false,
    this.dragDrop = false,
    this.voiceMessages = false,
    this.location = false,
    this.reactions = false,
    this.mention = false,
    this.pin = false,
    this.photoEdit = false,
    this.editDelete = false,
    this.search = false,
    this.topics = false,
    this.membersTab = false,
    this.userCreatedChannels = false,
    this.typing = false,
    this.readReceipts = false,
    this.presence = false,
    this.customBackground = false,
    this.bubbleStyle = false,
    this.customFont = false,
    this.hiddenTopics = const [],
    this.maxRespondents = 0,
    this.historyDays = 0,
    this.messageMaxLen = 0,
    this.fileMaxMb = 0,
    this.ratePerMin = 0,
  });

  /// Before a handshake object arrives, or against a server without plans.
  static const legacy = ChatCapabilities(
    attachments: true,
    dragDrop: true,
    voiceMessages: true,
    location: true,
    reactions: true,
    mention: true,
    pin: true,
    photoEdit: true,
    editDelete: true,
    search: true,
    topics: true,
    membersTab: true,
    userCreatedChannels: true,
    typing: true,
    readReceipts: true,
    presence: true,
    customBackground: true,
    bubbleStyle: true,
    customFont: true,
  );

  /// Tolerant: anything that is not a map yields [legacy] (no plan info);
  /// a map with missing or mistyped keys yields those keys OFF.
  factory ChatCapabilities.fromJson(Object? json) {
    if (json is! Map) return legacy;
    final f = json['features'] is Map ? json['features'] as Map : const {};
    final l = json['limits'] is Map ? json['limits'] as Map : const {};
    bool b(String k) => f[k] == true;
    int n(String k) {
      final v = l[k];
      return v is num && v >= 0 ? v.toInt() : 0;
    }

    // Accepted at the top level or under features; a non-list yields none.
    List<String> strList(Object? v) => v is List
        ? v.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : const <String>[];

    return ChatCapabilities(
      plan: json['plan']?.toString() ?? 'unknown',
      attachments: b('attachments'),
      dragDrop: b('drag_drop'),
      voiceMessages: b('voice_messages'),
      location: b('location'),
      reactions: b('reactions'),
      mention: b('mention'),
      pin: b('pin'),
      photoEdit: b('photo_edit'),
      editDelete: b('edit_delete'),
      search: b('search'),
      topics: b('topics'),
      membersTab: b('members_tab'),
      userCreatedChannels: b('user_created_channels'),
      typing: b('typing'),
      readReceipts: b('read_receipts'),
      presence: b('presence'),
      customBackground: b('custom_background'),
      bubbleStyle: b('bubble_style'),
      customFont: b('custom_font'),
      hiddenTopics: strList(json['hidden_topics'] ?? f['hidden_topics']),
      maxRespondents: n('max_respondents'),
      historyDays: n('history_days'),
      messageMaxLen: n('message_max_len'),
      fileMaxMb: n('file_max_mb'),
      ratePerMin: n('rate_per_min'),
    );
  }

  /// The photo / camera / file sheet has something to offer.
  bool get anyAttachmentKind => attachments || location;

  /// The current plan for this process. The socket updates it on every
  /// connect; widgets listen so a plan change lands on the next reconnect.
  static final ValueNotifier<ChatCapabilities> current =
      ValueNotifier<ChatCapabilities>(legacy);

  /// Handshake payload (socket event, token response, visitor session).
  static void apply(Object? json) {
    final next = ChatCapabilities.fromJson(json);
    if (next != current.value) current.value = next;
  }

  @override
  bool operator ==(Object other) =>
      other is ChatCapabilities && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;

  @override
  String toString() => 'ChatCapabilities($plan: '
      '${[
        attachments, dragDrop, voiceMessages, location, reactions, mention, pin,
        photoEdit,
        editDelete, search, topics, membersTab, userCreatedChannels, typing,
        readReceipts, presence, customBackground, bubbleStyle, customFont,
      ].map((e) => e ? 1 : 0).join()}, '
      '[${hiddenTopics.join(',')}], '
      '$maxRespondents/$historyDays/$messageMaxLen/$fileMaxMb/$ratePerMin)';
}
