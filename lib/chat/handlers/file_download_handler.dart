import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import '../models.dart';
import '../config/chat_attachment.dart';
import '../config/chat_config.dart';
import '../config/chat_logger.dart';
import '../config/chat_mime.dart';

/// Callback for app-specific UI feedback (snackbars, toasts, etc)
typedef OnUIFeedback = Function(String title, String message);

/// Callback for showing a system dialog to open a downloaded file
typedef OnFileDownloaded =
    Future<bool> Function(String fileName, String filePath);

class FileDownloadHandler {
  final ChatLogger _logger;
  final ChatConfig? _config;
  final OnUIFeedback? onError;
  final OnUIFeedback? onSuccess;
  final OnFileDownloaded? onFileDownloaded;

  FileDownloadHandler({
    required ChatLogger logger,
    ChatConfig? config,
    this.onError,
    this.onSuccess,
    this.onFileDownloaded,
  }) : _logger = logger,
       _config = config;

  /// Downloads [attachment] into the downloads directory.
  ///
  /// With [openAfterDownload] true (a tap on the attachment) the file is handed
  /// to the system player/viewer once it is on disk - also when a copy from an
  /// earlier download already exists. With false (a "Download" menu action) the
  /// file is only saved, and an existing copy is left untouched.
  Future<void> downloadFileWithSystemFallback(
    Message message,
    Map<String, dynamic> attachment,
    String attachmentType, {
    bool openAfterDownload = true,
  }) async {
    try {
      // Generic files use original filename (sanitized)
      // Images, videos, and audio use prefix convention
      final fileName = attachmentName(attachment);
      final fileUrl =
          attachment['asset_url'] as String? ??
          attachment['image_url'] as String?;

      if (fileUrl == null) {
        _logger.e('No asset URL in attachment');
        onError?.call('Error', 'No file data available');
        return;
      }

      // Determine if this should use prefix convention based on attachment type
      // attachmentType is already determined by caller: 'image', 'video', 'audio', 'voiceRecording', 'file'
      final shouldUsePrefixConvention =
          attachmentType == 'image' ||
          attachmentType == 'video' ||
          attachmentType == 'audio' ||
          attachmentType == 'voiceRecording';

      final generatedFileName = shouldUsePrefixConvention
          ? _generatePrefixedFileName(
              message,
              attachmentType,
              attachment['mime_type'] as String?,
            )
          : 'file_$fileName';

      // Sanitize the filename
      final sanitizedFileName = generatedFileName.replaceAll(
        RegExp(r'[<>:"/\\|?*]'),
        '_',
      );
      _logger.d(
        'Filename: $fileName, final: $sanitizedFileName, type: $attachmentType, usePrefix: $shouldUsePrefixConvention',
      );

      // Get downloads directory
      final downloadsDir = await getDownloadsDirectory();
      if (downloadsDir == null) {
        _logger.e('Downloads directory not available');
        onError?.call(
          'Error',
          'Downloads directory not available on this platform',
        );
        return;
      }

      final filePath = '${downloadsDir.path}/$sanitizedFileName';
      final file = File(filePath);

      final mimeType = attachment['mime_type'] as String?;

      if (await file.exists()) {
        _logger.i('File already exists in downloads: $filePath');
        await _handleFileReady(
          sanitizedFileName,
          filePath,
          openAfterDownload: openAfterDownload,
          mimeType: mimeType,
        );
        return;
      }

      // Download file bytes - handle both base64 data URIs and HTTP URLs
      Uint8List? fileBytes;

      // Handle base64 data URI (e.g., data:application/octet-stream;base64,ABC...)
      if (fileUrl.startsWith('data:') && fileUrl.contains(';base64,')) {
        _logger.d('Processing base64 data URI');
        final parts = fileUrl.split(';base64,');
        if (parts.length == 2) {
          final base64Data = parts[1];
          final padded = _addBase64Padding(base64Data);
          fileBytes = base64Decode(padded);
        }
      }
      // Handle HTTP/HTTPS URL
      else if (fileUrl.startsWith('http://') ||
          fileUrl.startsWith('https://')) {
        _logger.d('Downloading from HTTP URL: $fileUrl');
        try {
          final httpClient = HttpClient();
          final request = await httpClient.getUrl(Uri.parse(fileUrl));
          final headers =
              _config?.httpAuthHeaders() ?? const <String, String>{};
          headers.forEach(request.headers.set);
          final response = await request.close();
          if (response.statusCode == 200) {
            fileBytes ??= Uint8List.fromList(
              await response.expand((e) => e).toList(),
            );
          } else {
            _logger.e('Failed to download file: HTTP ${response.statusCode}');
          }
          httpClient.close();
        } catch (e) {
          _logger.e('Error downloading from HTTP URL: $e');
        }
      }

      if (fileBytes == null || fileBytes.isEmpty) {
        _logger.e('Failed to extract file bytes from attachment');
        onError?.call('Error', 'Failed to process file data');
        return;
      }

      // Write file to downloads directory
      await file.writeAsBytes(fileBytes);
      _logger.i('File downloaded and saved to: $filePath');

      // Notify about file ready
      await _handleFileReady(
        sanitizedFileName,
        filePath,
        openAfterDownload: openAfterDownload,
        mimeType: mimeType,
      );
    } catch (e) {
      _logger.e('Error downloading file: $e');
      onError?.call('Error', 'Failed to download file: $e');
    }
  }

  /// Generate prefixed filename based on attachment type and message timestamp
  String _generatePrefixedFileName(
    Message message,
    String attachmentType,
    String? mimeType,
  ) {
    // Determine prefix based on attachment type
    final prefix = _getPrefixFromAttachmentType(attachmentType);

    // Get extension from MIME type, or infer from attachment type. A MIME
    // type that reduces to `bin` (e.g. `application/octet-stream` on an audio
    // attachment) says nothing, so the attachment type answers instead.
    final fromMime = mimeType != null ? extensionForMimeType(mimeType) : null;
    final extension = fromMime != null && fromMime != 'bin'
        ? fromMime
        : _getExtensionFromAttachmentType(attachmentType);

    // Generate timestamp-based unique ID
    final dateString = message.updatedAt ?? message.createdAt;
    final dateTime = dateString != null
        ? DateTime.parse(dateString)
        : DateTime.now();
    final uniqueId = dateTime.millisecondsSinceEpoch.toString();

    return '${prefix}_$uniqueId.$extension';
  }

  /// Get prefix based on attachment type
  String _getPrefixFromAttachmentType(String attachmentType) {
    switch (attachmentType.toLowerCase()) {
      case 'image':
        return 'image';
      case 'video':
        return 'video';
      case 'audio':
        return 'audio';
      case 'voicerecording':
        return 'audio';
      default:
        return 'file';
    }
  }

  /// Get file extension based on attachment type as fallback
  String _getExtensionFromAttachmentType(String attachmentType) {
    switch (attachmentType.toLowerCase()) {
      case 'image':
        return 'jpg';
      case 'video':
        return 'mp4';
      case 'audio':
      case 'voicerecording':
        return 'ogg';
      default:
        return 'bin';
    }
  }

  /// Add padding to base64 string if needed for proper decoding
  String _addBase64Padding(String base64String) {
    final padLength = base64String.length % 4;
    if (padLength != 0) {
      return base64String + ('=' * (4 - padLength));
    }
    return base64String;
  }

  Future<void> _handleFileReady(
    String fileName,
    String filePath, {
    required bool openAfterDownload,
    String? mimeType,
  }) async {
    if (!openAfterDownload) {
      _logger.i('File saved, not opening (download only): $filePath');
      return;
    }

    // Ask app if it wants to open the file
    final shouldOpen =
        await onFileDownloaded?.call(fileName, filePath) ?? false;

    if (shouldOpen) {
      await openFileWithSystem(filePath, mimeType: mimeType);
    }
  }

  Future<void> openFileWithSystem(String filePath, {String? mimeType}) async {
    try {
      final type = openTypeForMimeType(mimeType);
      _logger.i('Opening file with system player: $filePath (type: $type)');
      final result = await OpenFile.open(filePath, type: type);
      if (result.type == ResultType.done) {
        _logger.i(
          'File opened successfully with system player: ${result.type}, message: ${result.message}',
        );
        return;
      }

      // Only `done` means the file actually reached a system app - a missing
      // handler (-1), missing file (-2) or denied read (-3) is a failure too.
      _logger.e('Error opening file: ${result.type} - ${result.message}');
      final detail = switch (result.type) {
        ResultType.noAppToOpen => 'No app found to open this file type',
        ResultType.fileNotFound => 'File not found',
        ResultType.permissionDenied => 'Permission denied - cannot open file',
        _ => result.message.isNotEmpty
            ? result.message
            : 'Could not open file',
      };
      onError?.call('Cannot Open File', detail);
    } catch (e) {
      _logger.e('Error opening file with system: $e');
      onError?.call('Error', 'Could not open file: $e');
    }
  }
}
