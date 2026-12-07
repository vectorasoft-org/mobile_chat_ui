import 'package:image_picker/image_picker.dart';
import 'reply_envelope.dart';

/// Discriminated union describing the type of channel to create.
/// Mirrors the `channel_type` field in the create-channel API contract.
sealed class ChannelType {
  const ChannelType();

  /// Serializes this channel type to the API's `channel_type` JSON shape.
  Map<String, dynamic> toJson();
}

/// A support channel: `{ "type": "support" }`.
class SupportChannelType extends ChannelType {
  const SupportChannelType();

  @override
  Map<String, dynamic> toJson() => {'type': 'support'};
}

/// A package channel: `{ "type": "package", "package_id": <id> }`.
class PackageChannelType extends ChannelType {
  final int packageId;

  const PackageChannelType(this.packageId);

  @override
  Map<String, dynamic> toJson() => {'type': 'package', 'package_id': packageId};
}

/// A room the host backend opened for the signed-in member: which channel,
/// who they are in it, and the single-use token for the first socket connect.
class ChatSession {
  final String channelId;
  final String userId;
  final String token;

  const ChatSession({
    required this.channelId,
    required this.userId,
    required this.token,
  });
}

/// One person in a room, as the host knows them.
class ChatMember {
  /// The id the room's messages carry as their sender.
  final String id;

  /// The host's official code for this person (`official_code`), when the
  /// roster sent one. This is what the UI shows beside their name; [id] is
  /// only the transport key, and the two are not always the same string.
  final String? code;

  final String? name;
  final String? role;

  const ChatMember({required this.id, this.code, this.name, this.role});

  /// One roster row. The host sends either `{user_code, user_class}` or
  /// `{official_code, name, role}`; a host that sends both ids gets the chat
  /// id as [id] (what messages carry) and the official code as [code].
  factory ChatMember.fromJson(Map<dynamic, dynamic> r) => ChatMember(
    id: (r['user_code'] ?? r['user_id'] ?? r['official_code'] ?? '').toString(),
    code: r['official_code']?.toString(),
    name: r['name']?.toString(),
    role: (r['role'] ?? r['user_class'])?.toString(),
  );
}

class Message {
  final String id;
  final String sender;

  /// The sender's display name, when the engine sent one (`author` on
  /// history and live messages). Shown over the raw id - a public visitor
  /// cannot list members to resolve names any other way.
  final String? author;
  final String? text;
  final List<Map<String, dynamic>>? attachments;

  /// Extra per-message data the engine sends alongside text/attachments.
  /// Currently carries `reply` (the quoted target) when the server has split
  /// the reply envelope; see [reply] / [displayText].
  final Map<String, dynamic>? metadata;
  final bool isSending;
  final String? createdAt;
  final String? updatedAt;
  final bool isDeleted;

  Message({
    required this.id,
    required this.sender,
    this.author,
    this.text,
    this.attachments,
    this.metadata,
    this.isSending = false,
    this.createdAt,
    this.updatedAt,
    this.isDeleted = false,
  });

  /// The message this one replies to, if any. Tolerates both wire shapes:
  /// a server-provided `metadata.reply`, or a raw `vschat-reply:` header still
  /// glued onto [text].
  ReplyRef? get reply => resolveReply(text, metadata).reply;

  /// The user-facing text with any `vschat-reply:` header removed. Null when
  /// there is nothing left to show (e.g. a reply with an empty body).
  String? get displayText {
    final t = resolveReply(text, metadata).text;
    return t.isEmpty ? null : t;
  }

  /// Factory constructor to parse Stream Chat API response format
  factory Message.fromStreamChatJson(Map<String, dynamic> json) {
    // Try multiple fields for user ID: official_code, user_id, then user.id
    final userId =
        json['official_code'] as String? ??
        json['author_id'] as String? ??
        json['user_id'] as String? ??
        json['user']?['id'] as String? ??
        'unknown';
    final messageText = json['text'] ?? '';
    final attachmentsData = json['attachments'] as List?;
    final deletedAt = json['deleted_at'];
    final isDeleted = deletedAt != null || (json['deleted'] as bool? ?? false);

    List<Map<String, dynamic>>? attachments;
    if (attachmentsData != null && attachmentsData.isNotEmpty) {
      attachments = attachmentsData.cast<Map<String, dynamic>>();
    }

    final metadataData = json['metadata'];
    final Map<String, dynamic>? metadata = metadataData is Map
        ? metadataData.cast<String, dynamic>()
        : null;

    return Message(
      id: json['id'] ?? json['message_id'] ?? '',
      sender: userId,
      author: (json['author'] ?? json['user']?['name']) as String?,
      text: messageText.isEmpty ? null : messageText,
      attachments: attachments,
      metadata: metadata,
      createdAt: json['created_at'],
      updatedAt: json['updated_at'],
      isDeleted: isDeleted,
    );
  }
}

class AttachmentFile {
  final String type;
  final XFile file;
  final String mimeType;

  AttachmentFile({
    required this.type,
    required this.file,
    required this.mimeType,
  });
}

/// A single image or video to be sent as part of a media message.
/// Multiple of these are grouped into one message with multiple attachments.
class MediaAttachment {
  final XFile file;
  final bool isVideo;
  final int imageWidth;
  final int imageHeight;

  MediaAttachment({
    required this.file,
    required this.isVideo,
    this.imageWidth = 1080,
    this.imageHeight = 1080,
  });
}

class UploadFileResponse {
  final String fileUrl;

  UploadFileResponse({
    required this.fileUrl,
  });
}
