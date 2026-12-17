import 'dart:convert';

import 'package:flutter/widgets.dart' show Widget;

import 'chat_logger.dart';
import '../context_card.dart';
import '../storage/api/chat_storage_adapter.dart';
import '../models.dart';
import 'chat_format.dart';
import 'chat_offline.dart';
import 'chat_sender_roles.dart';
import 'chat_theme.dart';

/// Central configuration object for the chat module
/// All dependencies are supplied at instantiation time
/// See HomePage or similar for example initialization
class ChatConfig {
  /// API Configuration
  final String baseUrl;
  final String apiKey;

  /// Optional access token from the host application, sent as
  /// `Authorization: Bearer <token>` on every HTTP client request.
  final String? httpClientApiKey;

  /// The type of channel to create during service initialization.
  /// Defaults to a support channel.
  final ChannelType channelType;

  final String socketBaseUrl;

  /// A room the host has ALREADY opened (DMS: open-channel). When set,
  /// [channelType] is ignored: no /chat/sign-jwt, no /chat/create-channel,
  /// and the member's id comes from here, not from [storage].
  final ChatSession? session;

  /// A fresh socket token for every reconnect - chat-service accepts each
  /// token once. Without it a dropped socket stays down.
  final Future<String?> Function()? tokenProvider;

  /// Who is in the room, for the Members tab. The chat service does not
  /// list members to end users, so only the host can answer.
  final Future<List<ChatMember>> Function()? membersProvider;

  /// The host's CURRENT request headers (`Authorization`, app version, ...),
  /// read per request so a refreshed login token is picked up. Sent on every
  /// call to [baseUrl] and every file fetched from it. Wins over
  /// [httpClientApiKey].
  final Map<String, String> Function()? requestHeaders;

  /// Photos, files, voice notes and location in the composer. Off for a
  /// member who has no host to upload through (a public visitor): text only.
  final bool attachmentsEnabled;

  /// The role chip next to a sender's name, and the colour per role.
  final ChatSenderRoles senderRoles;

  /// What survives a dead network: the outbox, the saved page, or neither.
  /// Both halves are off by default - see [ChatOffline].
  final ChatOffline offline;

  /// What this room is about, as the HOST described it, when the session
  /// already carried one. The engine's own copy (`channel-details`) replaces
  /// it once the socket answers; this is what the card shows until then, and
  /// what it shows at all for a host that sends the card with the session.
  final ChatContextCard? contextCard;

  /// How `money` and `date` card values are turned into text. One path, no
  /// format literals in any widget.
  final ChatFormat format;

  /// Opens a context card's host-space deeplink (`dms://package/718421`).
  /// Null - no handler - and the card draws no way through: the package
  /// cannot know what the host's URL space means.
  final Future<void> Function(String deeplink)? onCardDeeplink;

  /// Resolves a context card's opaque `icon` token to a picture. Null, or a
  /// null answer, and the card draws no icon.
  final Widget? Function(String token, double size)? cardIcon;

  /// Theme Configuration
  final ChatTheme theme;

  /// Logger Implementation
  final ChatLogger logger;

  /// Storage Adapter
  final ChatStorageAdapter storage;

  /// Storage Keys
  final String userDataKey;
  final String messageCacheKey;
  final String themeKey;

  /// User ID Configuration
  /// Field name to extract user ID from userData (e.g., 'official_code', 'user_id')
  final String userIdField;

  /// Fallback user ID fields to try if primary field not found
  final List<String> userIdFieldFallbacks;

  /// UI Configuration
  final double scrollThreshold;
  final double inputAreaDefaultHeight;
  final double maxImageWidth;
  final double maxImageHeight;

  /// Message type configuration
  final String messageTypeText;
  final String attachmentTypeImage;
  final String attachmentTypeFile;
  final String attachmentTypeVoice;
  final String attachmentTypeAudio;
  final String attachmentTypeVideo;

  /// Convenience helper returning auth headers for direct HTTP requests to
  /// [baseUrl] (e.g. `NetworkImage`, `CachedNetworkImage`, raw downloads).
  ///
  /// Returns `{'Authorization': 'Bearer <token>'}` when [httpClientApiKey] is
  /// set, otherwise an empty map so it can be spread into headers unconditionally.
  Map<String, String> httpAuthHeaders() {
    final headers = requestHeaders?.call();
    if (headers != null) return headers;
    final token = httpClientApiKey;
    if (token == null || token.isEmpty) return const {};
    return {'Authorization': 'Bearer $token'};
  }

  /// The member's chat id: the host's session, else the app's stored user.
  String? resolveUserId() {
    final fromSession = session?.userId;
    if (fromSession != null) return fromSession;
    final json = storage.getString(userDataKey);
    if (json == null) return null;
    final userData = jsonDecode(json) as Map<String, dynamic>;
    for (final field in [userIdField, ...userIdFieldFallbacks]) {
      final value = userData[field]?.toString();
      if (value != null) return value;
    }
    return null;
  }

  /// Where an uploaded object ([fullPath] from `/chat/resource`) is served.
  /// Fetch it with [httpAuthHeaders]. Leading/trailing slashes on [fullPath]
  /// are stripped so a URL built here for an optimistic send matches the one
  /// the inbound rebasing produces for the same object — otherwise, when the
  /// server returns a full_path with a leading slash, a sender's own ghost
  /// image gets a `…/resource//<path>` URL that fails to load (a broken-image
  /// box) until the socket echo replaces the ghost.
  String resourceUrl(String? fullPath) =>
      '$baseUrl/chat/resource/${_stripSlashes(fullPath ?? '')}';

  /// A message's attachment URL was minted by the SENDER's surface - another
  /// app class's API path, or the web widget's storage URL - and is stored on
  /// the message verbatim, so it is not fetchable from this app's auth realm.
  /// The surface-neutral locator is the object's storage full_path
  /// (`<subs_id>/<channel>/<key>`), which every known mint carries after a
  /// `/resource/` segment; [object] (the engine's attachment object block) may
  /// carry it as `full_path`. Rebase it onto THIS app's own member-gated
  /// resource route; an unknown shape passes through untouched. Idempotent on
  /// our own URLs.
  String? rebaseAttachmentUrl(String? url, [Map<String, dynamic>? object]) {
    if (url == null || url.isEmpty || url.startsWith('data:')) {
      final fullPath = object?['full_path']?.toString();
      if (fullPath == null || fullPath.isEmpty) return url;
      return resourceUrl(_stripSlashes(fullPath));
    }
    const marker = '/resource/';
    final i = url.indexOf(marker);
    if (i >= 0) {
      var tail = url.substring(i + marker.length);
      final q = tail.indexOf('?');
      if (q >= 0) tail = tail.substring(0, q);
      if (tail.isNotEmpty) return resourceUrl(_stripSlashes(tail));
    }
    final fullPath = object?['full_path']?.toString();
    if (fullPath != null && fullPath.isNotEmpty) {
      return resourceUrl(_stripSlashes(fullPath));
    }
    return url;
  }

  static String _stripSlashes(String s) =>
      s.replaceAll(RegExp(r'^/+|/+$'), '');

  /// Rebase every URL an incoming message's attachments carry (in place).
  /// The `object.full_path` fallback only applies to the attachment's PRIMARY
  /// url key - a video's thumb is a different object than its asset.
  void rebaseAttachments(List<Map<String, dynamic>>? attachments) {
    if (attachments == null) return;
    for (final a in attachments) {
      final object = a['object'] is Map
          ? (a['object'] as Map).cast<String, dynamic>()
          : null;
      final type = a['type']?.toString();
      final primaryKey = type == 'image'
          ? 'image_url'
          : type == 'location'
              ? 'thumb_url'
              : 'asset_url';
      for (final k in const ['image_url', 'asset_url', 'thumb_url']) {
        final v = a[k]?.toString();
        if (v == null && k != primaryKey) continue;
        final r = rebaseAttachmentUrl(v, k == primaryKey ? object : null);
        if (r != null && r != v) a[k] = r;
      }
    }
  }

  const ChatConfig({
    required this.baseUrl,
    required this.apiKey,
    this.httpClientApiKey,
    this.channelType = const SupportChannelType(),
    required this.socketBaseUrl,
    this.session,
    this.tokenProvider,
    this.requestHeaders,
    this.membersProvider,
    this.attachmentsEnabled = true,
    this.senderRoles = const ChatSenderRoles(),
    this.offline = ChatOffline.off,
    this.contextCard,
    this.format = const ChatFormat(),
    this.onCardDeeplink,
    this.cardIcon,
    required this.theme,
    required this.logger,
    required this.storage,
    this.userDataKey = 'userData',
    this.messageCacheKey = 'messagesCache',
    this.themeKey = 'selectedTheme',
    this.userIdField = 'official_code',
    this.userIdFieldFallbacks = const ['user_id', 'id'],
    this.scrollThreshold = 100,
    this.inputAreaDefaultHeight = 56,
    this.maxImageWidth = 1080,
    this.maxImageHeight = 1080,
    this.messageTypeText = 'text',
    this.attachmentTypeImage = 'image',
    this.attachmentTypeFile = 'file',
    this.attachmentTypeVoice = 'voiceRecording',
    this.attachmentTypeAudio = 'audio',
    this.attachmentTypeVideo = 'video',
  });

  /// Create a copy with modified fields
  ChatConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? httpClientApiKey,
    ChannelType? channelType,
    String? socketBaseUrl,
    ChatSession? session,
    Future<String?> Function()? tokenProvider,
    Map<String, String> Function()? requestHeaders,
    Future<List<ChatMember>> Function()? membersProvider,
    bool? attachmentsEnabled,
    ChatSenderRoles? senderRoles,
    ChatOffline? offline,
    ChatContextCard? contextCard,
    ChatFormat? format,
    Future<void> Function(String deeplink)? onCardDeeplink,
    Widget? Function(String token, double size)? cardIcon,
    ChatTheme? theme,
    ChatLogger? logger,
    ChatStorageAdapter? storage,
    String? userDataKey,
    String? themeKey,
    String? userIdField,
    List<String>? userIdFieldFallbacks,
  }) {
    return ChatConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      httpClientApiKey: httpClientApiKey ?? this.httpClientApiKey,
      channelType: channelType ?? this.channelType,
      socketBaseUrl: socketBaseUrl ?? this.socketBaseUrl,
      session: session ?? this.session,
      tokenProvider: tokenProvider ?? this.tokenProvider,
      requestHeaders: requestHeaders ?? this.requestHeaders,
      membersProvider: membersProvider ?? this.membersProvider,
      attachmentsEnabled: attachmentsEnabled ?? this.attachmentsEnabled,
      senderRoles: senderRoles ?? this.senderRoles,
      offline: offline ?? this.offline,
      contextCard: contextCard ?? this.contextCard,
      format: format ?? this.format,
      onCardDeeplink: onCardDeeplink ?? this.onCardDeeplink,
      cardIcon: cardIcon ?? this.cardIcon,
      theme: theme ?? this.theme,
      logger: logger ?? this.logger,
      storage: storage ?? this.storage,
      userDataKey: userDataKey ?? this.userDataKey,
      themeKey: themeKey ?? this.themeKey,
      userIdField: userIdField ?? this.userIdField,
      userIdFieldFallbacks: userIdFieldFallbacks ?? this.userIdFieldFallbacks,
    );
  }

  /// Debug-friendly representation.
  ///
  /// Secrets (`apiKey`, `httpClientApiKey`) are redacted to avoid leaking
  /// credentials into logs.
  @override
  String toString() {
    String redact(String? value) {
      if (value == null || value.isEmpty) return 'null';
      if (value.length <= 4) return '****';
      return '****${value.substring(value.length - 4)}';
    }

    return 'ChatConfig('
        'baseUrl: $baseUrl, '
        'apiKey: ${redact(apiKey)}, '
        'httpClientApiKey: ${redact(httpClientApiKey)}, '
        'channelType: ${channelType.runtimeType}, '
        'socketBaseUrl: $socketBaseUrl, '
        'session: ${session?.channelId}, '
        'theme: ${theme.runtimeType}, '
        'logger: ${logger.runtimeType}, '
        'storage: ${storage.runtimeType}, '
        'userDataKey: $userDataKey, '
        'messageCacheKey: $messageCacheKey, '
        'themeKey: $themeKey, '
        'userIdField: $userIdField, '
        'userIdFieldFallbacks: $userIdFieldFallbacks, '
        'scrollThreshold: $scrollThreshold, '
        'inputAreaDefaultHeight: $inputAreaDefaultHeight, '
        'maxImageWidth: $maxImageWidth, '
        'maxImageHeight: $maxImageHeight, '
        'messageTypeText: $messageTypeText, '
        'attachmentTypeImage: $attachmentTypeImage, '
        'attachmentTypeFile: $attachmentTypeFile, '
        'attachmentTypeVoice: $attachmentTypeVoice, '
        'attachmentTypeAudio: $attachmentTypeAudio, '
        'attachmentTypeVideo: $attachmentTypeVideo)';
  }
}
