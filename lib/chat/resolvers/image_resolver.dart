import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_view/photo_view.dart';

import '../config/chat_config.dart';
import '../config/chat_theme_provider.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../config/chat_capabilities.dart';
import '../services/chat_localizations.dart';
import '../widgets/photo_editor_page.dart';

abstract class AttachmentResolver {
  Widget buildWidget(Map<String, dynamic> attachment, Message message);
  Widget buildSmallPreview(Map<String, dynamic> attachment);
  Future<Uint8List?> extractImageBytes(
    Map<String, dynamic> attachment,
    bool isAsset,
  );
}

class RealImageResolver implements AttachmentResolver {
  static const double _maxImageHeight = 350;

  final ChatService? chatService;
  final ChatConfig? chatConfig;

  RealImageResolver({this.chatService, this.chatConfig});

  /// Headers for loading images served from the chat backend.
  Map<String, String> get _httpHeaders =>
      chatConfig?.httpAuthHeaders() ?? const {};

  @override
  Widget buildWidget(Map<String, dynamic> attachment, Message message) {
    final imageUrl = attachment['image_url'] ?? attachment['url'] ?? '';

    return Builder(
      builder: (context) {
        return GestureDetector(
          onTap: () => showImageViewer(context, message, imageUrl: imageUrl),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 350,
              child: _isDataUri(imageUrl)
                  ? _buildDataUriImage(imageUrl, 350, _maxImageHeight)
                  : CachedNetworkImage(
                      imageUrl: imageUrl,
                      httpHeaders: _httpHeaders,
                      fit: BoxFit.cover,
                      errorWidget: (context, url, error) {
                        final theme = ChatThemeProvider.of(context);
                        return Container(
                          width: 350,
                          height: _maxImageHeight,
                          decoration: BoxDecoration(
                            color: theme.inputBackground,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.image_not_supported,
                            color: theme.textPrimary,
                          ),
                        );
                      },
                    ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget buildSmallPreview(Map<String, dynamic> attachment) {
    final imageUrl = attachment['asset_url'] ?? attachment['url'] ?? '';

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: _isDataUri(imageUrl)
          ? _buildDataUriImage(imageUrl, 40, 40)
          : CachedNetworkImage(
              imageUrl: imageUrl,
              httpHeaders: _httpHeaders,
              width: 40,
              height: 40,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) {
                final theme = ChatThemeProvider.of(context);
                return Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.inputBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.image,
                    size: 20,
                    color: theme.textPrimary,
                  ),
                );
              },
            ),
    );
  }

  bool _isDataUri(String url) => url.startsWith('data:');

  Widget _buildDataUriImage(String dataUri, double width, double height) {
    final bytes = _decodeDataUri(dataUri);
    if (bytes == null) {
      return Container(
        width: width,
        height: height,
        color: Colors.grey[300],
        child: const Icon(Icons.image_not_supported),
      );
    }
    return Image.memory(
      bytes,
      width: width,
      height: height,
      fit: BoxFit.cover,
      gaplessPlayback: true,
    );
  }

  Uint8List? _decodeDataUri(String dataUri) {
    final commaIndex = dataUri.indexOf(',');
    if (commaIndex == -1) return null;
    final base64Part = dataUri.substring(commaIndex + 1);
    try {
      return base64Decode(base64Part);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> extractImageBytes(
    Map<String, dynamic> attachment,
    bool isAsset,
  ) async {
    return null;
  }

  void showImageViewer(
    BuildContext context,
    Message message, {
    String? imageUrl,
    Uint8List? imageBytes,
  }) {
    final theme = ChatThemeProvider.of(context);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatThemeProvider(
          theme: theme,
          child: Builder(
            builder: (innerContext) {
              return Scaffold(
                backgroundColor: theme.videoControlBackground,
                appBar: AppBar(
                  backgroundColor: theme.videoControlBackground,
                  iconTheme: IconThemeData(color: theme.videoControlIcon),
                  actions: [
                    if (ChatCapabilities.current.value.photoEdit)
                      IconButton(
                        icon: Icon(Icons.edit, color: theme.videoControlIcon),
                        tooltip:
                            ChatLocalizations.text(innerContext, 'editPhoto'),
                        onPressed: () => _editAndResend(
                          innerContext,
                          message,
                          imageUrl: imageUrl,
                          imageBytes: imageBytes,
                        ),
                      ),
                    IconButton(
                      icon: Icon(
                        Icons.download_rounded,
                        color: theme.videoControlIcon,
                      ),
                      onPressed: () async {
                        try {
                          final downloadsDir = await getDownloadsDirectory();
                          if (downloadsDir == null) {
                            if (innerContext.mounted) {
                              ScaffoldMessenger.of(innerContext).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Downloads directory not found',
                                  ),
                                ),
                              );
                            }
                            return;
                          }

                          if (chatService == null) {
                            if (innerContext.mounted) {
                              ScaffoldMessenger.of(innerContext).showSnackBar(
                                const SnackBar(
                                  content: Text('Download service unavailable'),
                                ),
                              );
                            }
                            return;
                          }

                          final downloadedPath = await chatService!
                              .downloadFile(
                                message: message,
                                imageUrl: imageUrl,
                                fileExtension: 'jpg',
                              );

                          if (downloadedPath != null &&
                              downloadedPath.isNotEmpty &&
                              innerContext.mounted) {
                            ScaffoldMessenger.of(innerContext).showSnackBar(
                              const SnackBar(
                                content: Text('Image saved to Downloads'),
                                duration: Duration(milliseconds: 1500),
                              ),
                            );
                          }
                        } catch (_) {
                          if (innerContext.mounted) {
                            ScaffoldMessenger.of(innerContext).showSnackBar(
                              const SnackBar(
                                content: Text('Failed to download image'),
                                duration: Duration(milliseconds: 1500),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
                body: PhotoView(
                  imageProvider: imageUrl != null
                      ? _getImageProvider(imageUrl)
                      : MemoryImage(imageBytes!) as ImageProvider,
                  minScale: PhotoViewComputedScale.contained,
                  maxScale: PhotoViewComputedScale.covered * 2,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Opens the editor on the viewed photo and sends the result as a NEW image
  /// message — chat messages are immutable, so the original is never changed.
  /// A network image is downloaded to a temp file first, with a brief progress
  /// state; failures show a short message. Cancel leaves the viewer unchanged.
  Future<void> _editAndResend(
    BuildContext ctx,
    Message message, {
    String? imageUrl,
    Uint8List? imageBytes,
  }) async {
    final svc = chatService;
    if (svc == null) {
      _snack(ctx, 'editOpenError');
      return;
    }

    Uint8List? bytes = imageBytes;
    if (bytes == null) {
      showDialog<void>(
        context: ctx,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      try {
        final path = await svc.downloadFile(
          message: message,
          imageUrl: imageUrl,
          fileExtension: 'jpg',
        );
        if (path != null && path.isNotEmpty) {
          bytes = await File(path).readAsBytes();
        }
      } catch (e) {
        chatConfig?.logger.e('Error loading image to edit', error: e);
      }
      if (ctx.mounted) Navigator.of(ctx).pop(); // dismiss the progress dialog
    }

    if (bytes == null) {
      if (ctx.mounted) _snack(ctx, 'editOpenError');
      return;
    }
    if (!ctx.mounted) return;

    final edited = await PhotoEditorPage.edit(ctx, bytes);
    if (edited == null || !ctx.mounted) return; // cancelled — stay on viewer

    final channelId = svc.getChannelId();
    if (channelId == null) {
      _snack(ctx, 'editSendError');
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final tempPath =
          '${dir.path}/edit_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(tempPath).writeAsBytes(edited, flush: true);
      await svc.sendImage(
        channelId: channelId,
        imageFile: XFile(tempPath, name: 'photo.png', mimeType: 'image/png'),
        imageWidth: 1080,
        imageHeight: 1080,
      );
      if (ctx.mounted) Navigator.of(ctx).pop(); // back to chat; new photo shows
    } catch (e) {
      chatConfig?.logger.e('Error sending edited image', error: e);
      if (ctx.mounted) _snack(ctx, 'editSendError');
    }
  }

  void _snack(BuildContext ctx, String key) {
    if (!ctx.mounted) return;
    ScaffoldMessenger.of(ctx).showSnackBar(
      SnackBar(
        content: Text(ChatLocalizations.text(ctx, key)),
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  ImageProvider _getImageProvider(String url) {
    if (url.startsWith('file://')) {
      final filePath = url.replaceFirst('file://', '');
      return FileImage(File(filePath));
    }
    if (url.startsWith('data:')) {
      final bytes = _decodeDataUri(url);
      if (bytes != null) {
        return MemoryImage(bytes);
      }
    }
    return NetworkImage(url, headers: _httpHeaders);
  }
}

class ImageDimensions {
  final int width;
  final int height;

  ImageDimensions({required this.width, required this.height});
}
