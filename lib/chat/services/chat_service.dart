import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import '../models.dart';
import '../context_card.dart';
import '../config/chat_theme.dart';
import '../config/chat_service_listener.dart';

enum GetMessageOpt {
  lt,
  lte,
}

@immutable
class MessageFilter {
  final String refMessageOpt;
  final String refMessageId;

  const MessageFilter({
    required this.refMessageOpt,
    required this.refMessageId,
  });
}

abstract class ChatService {
  dynamic get client;

  FutureOr<void> initialize() {}
  FutureOr<void> dispose() {}

  /// Register a listener to receive state change notifications
  void addListener(ChatServiceListener listener);

  /// Unregister a listener
  void removeListener(ChatServiceListener listener);

  /// Get current cached messages
  List<Message> getMessagesCache();

  /// Get currently selected theme
  ChatTheme getSelectedTheme();

  /// Get cached channel name
  String getCachedChannelName();

  /// Get the resolved channel id (created during initialization).
  /// Returns null if the channel has not been created yet.
  String? getChannelId();

  /// Get cached user name
  String getCachedUserName();

  /// Get cached user code/ID
  String getCachedUserCode();

  /// Get cached user avatar URL
  String? getCachedUserAvatarUrl();

  /// Set currently selected theme
  void setSelectedTheme(ChatTheme theme);

  /// Set cached channel name
  void setChannelName(String name);

  /// Set cached user name
  void setUserName(String name);

  /// Set cached user code/ID
  void setUserCode(String code);

  /// Set cached user avatar URL
  void setUserAvatarUrl(String? url);

  Future<List<Message>> getMessages({
    required String channelId,
    int limit = 20,
    GetMessageOpt? getMessageOpt,
    String? optMessageId,
  });

  Future<void> sendMessage({
    required String channelId,
    required String messageText,
  });

  Future<void> sendAttachment({
    required String channelId,
    required Map<String, dynamic> attachment,
  });

  Future<void> sendImage({
    required String channelId,
    required XFile imageFile,
    required int imageWidth,
    required int imageHeight,
    String? messageText,
  });

  Future<void> sendVideo({
    required String channelId,
    required XFile videoFile,
    String? messageText,
  });

  /// Send multiple images/videos as a single message with multiple attachments.
  Future<void> sendMedia({
    required String channelId,
    required List<MediaAttachment> media,
    String? messageText,
  });

  Future<void> sendFile({
    required String channelId,
    required XFile file,
    String? messageText,
  });

  /// Send multiple files as a single message with multiple attachments.
  /// All files are sent as generic 'file' attachments.
  Future<void> sendFiles({
    required String channelId,
    required List<XFile> files,
    String? messageText,
  });

  Future<void> sendVoiceRecording({
    required String channelId,
    required String filePath,
    required int durationMilliseconds,
  });

  /// Send a location attachment (e.g. the user's current location).
  ///
  /// The map preview thumbnail is uploaded to the external storage service
  /// and its URL is baked into the attachment as `thumb_url`.
  ///
  /// If [thumbnailBytes] is provided (typically fetched once by the
  /// confirmation dialog), it is uploaded directly without re-downloading.
  /// Otherwise the service downloads the thumbnail itself.
  Future<void> sendLocation({
    required String channelId,
    required double latitude,
    required double longitude,
    String? messageText,
    Uint8List? thumbnailBytes,
  });

  /// Download the raw location-map thumbnail PNG for the given URL.
  /// Used by the send-location confirmation dialog to fetch the preview once;
  /// the bytes can then be handed to [sendLocation] via [thumbnailBytes].
  Future<Uint8List?> fetchLocationThumbnailBytes(String url);

  Future<void> deleteMessage({
    required String channelId,
    required String messageId,
  });

  Future<String?> downloadFile({
    required Message message,
    String? imageUrl,
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
  });

  Future<String?> getChannelName({
    required String channelId,
  });

  /// The room as the engine describes it: its name, and the context card the
  /// host pushed for it. One round trip for both - the room needs them
  /// together, before its first frame.
  ///
  /// The default answers with the name alone, so a service that knows nothing
  /// about cards stays valid; [RealChatService] overrides it.
  Future<ChatChannelDetails> getChannelDetails({
    required String channelId,
  }) async => ChatChannelDetails(name: await getChannelName(channelId: channelId));
}

/// What `channel-details` says about a room. Either field may be null: a room
/// with no name, or - until the host pushes one - no card.
class ChatChannelDetails {
  const ChatChannelDetails({this.name, this.card});

  final String? name;
  final ChatContextCard? card;
}
