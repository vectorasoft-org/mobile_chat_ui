import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import '../config/chat_config.dart';
import '../services/chat_service.dart';
import '../models.dart';
import 'chat_input_bar.dart';
import 'chat_input_content.dart';
import 'chat_mentions.dart';
import 'photo_editor_page.dart';
import '../config/chat_capabilities.dart';
import 'send_location_dialog.dart';
import '../controllers/recording_controller.dart';

class ChatInputSection extends StatefulWidget {
  final String channelId;
  final ChatConfig chatConfig;
  final ChatService chatService;
  final RecordingController recordingController;
  final VoidCallback onMessageSent;
  final VoidCallback onRecordingStart;
  final VoidCallback onRecordingCancel;
  final Future<bool> Function() hasPermission;
  final Future<bool> Function() requestPermission;
  final Future<void> Function(String filePath, int durationMilliseconds)
  onRecordingComplete;

  /// The room's roster and the reader's own code, for the @-mention picker.
  /// The picker stays off when the room lists no members.
  final List<ChatMember> members;
  final String? selfCode;

  const ChatInputSection({
    super.key,
    required this.channelId,
    required this.chatConfig,
    required this.chatService,
    required this.recordingController,
    required this.onMessageSent,
    required this.onRecordingStart,
    required this.onRecordingCancel,
    required this.hasPermission,
    required this.requestPermission,
    required this.onRecordingComplete,
    this.members = const [],
    this.selfCode,
  });

  @override
  State<ChatInputSection> createState() => _ChatInputSectionState();
}

class _ChatInputSectionState extends State<ChatInputSection> {
  late TextEditingController textInputMessageController;
  late FocusNode _textInputFocusNode;
  final ImagePicker _imagePicker = ImagePicker();
  bool _isRecording = false;
  Stream<double>? _volumeStream;
  String? _pendingRecordingPath;
  int? _pendingRecordingDurationMs;

  @override
  void initState() {
    super.initState();
    textInputMessageController = TextEditingController();
    textInputMessageController.addListener(_syncMentions);
    _textInputFocusNode = FocusNode();
    _textInputFocusNode.addListener(_onFocusChange);

    // Wire up amplitude stream from recording controller
    _volumeStream = widget.recordingController.amplitudeStream;

    // Listen to recording controller state changes to rebuild when duration updates
    widget.recordingController.addListener(_onRecordingControllerChanged);
  }

  @override
  void dispose() {
    textInputMessageController.dispose();
    _textInputFocusNode.removeListener(_onFocusChange);
    _textInputFocusNode.dispose();
    widget.recordingController.removeListener(_onRecordingControllerChanged);
    super.dispose();
  }

  void _onFocusChange() {
    setState(() {});
  }

  /// The `@query` at the caret and who it matches; empty when none is open.
  MentionToken? _mentionToken;
  List<ChatMember> _mentionRows = const [];

  void _syncMentions() {
    final token =
        widget.members.isNotEmpty && ChatCapabilities.current.value.mention
        ? MentionToken.at(textInputMessageController.value)
        : null;
    final rows = token == null
        ? const <ChatMember>[]
        : mentionMatches(widget.members, token, selfCode: widget.selfCode);
    if (rows.isEmpty && _mentionRows.isEmpty) return;
    setState(() {
      _mentionToken = rows.isEmpty ? null : token;
      _mentionRows = rows;
    });
  }

  void _pickMention(ChatMember member) {
    final token = _mentionToken;
    if (token == null) return;
    textInputMessageController.value = applyMention(
      textInputMessageController.value,
      token,
      member,
    );
  }

  /// Runs the pre-send photo editor when the plan allows it. Returns the
  /// (possibly edited) file to send, or null if the user cancelled the editor
  /// (the caller must then send nothing). When the plan does not include
  /// photo editing the original file is returned unchanged.
  Future<XFile?> _maybeEditPhoto(XFile original) async {
    if (!ChatCapabilities.current.value.photoEdit) return original;
    final Uint8List bytes = await original.readAsBytes();
    if (!mounted) return original;
    final edited = await PhotoEditorPage.edit(context, bytes);
    if (edited == null) return null; // cancelled in the editor
    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/edit_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(path).writeAsBytes(edited, flush: true);
      return XFile(path, name: 'photo.png', mimeType: 'image/png');
    } catch (e) {
      widget.chatConfig.logger.e('Error saving edited photo', error: e);
      return original;
    }
  }

  /// Called when recording controller state changes (duration updates, state transitions)
  void _onRecordingControllerChanged() {
    // Rebuild to update the display with new duration from controller
    setState(() {});
  }

  void _handleRecordingStart() {
    setState(() {
      _isRecording = true;
    });

    widget.onRecordingStart();
  }

  void _handleRecordingCancel() {
    setState(() {
      _isRecording = false;
    });
    widget.onRecordingCancel();
  }

  /// Format recording duration to MM:SS.T format (e.g., "01:23.4")
  /// Duration is in milliseconds from RecordingController
  String _formatRecordingTime(int durationMilliseconds) {
    final totalSeconds = durationMilliseconds ~/ 1000;
    final milliseconds = durationMilliseconds % 1000;
    final tenths = milliseconds ~/ 100; // First digit of milliseconds
    final minutes = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}.$tenths';
  }

  @override
  Widget build(BuildContext context) {
    // The bar keeps ONE slot whether or not the picker is open: moving it
    // would remount the text field and drop its focus (the keyboard closes).
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _mentionRows.isEmpty
            ? const SizedBox.shrink()
            : ChatMentionPicker(members: _mentionRows, onPick: _pickMention),
        _buildBar(),
      ],
    );
  }

  Widget _buildBar() {
    return ChatInputBar(
      attachmentsEnabled: widget.chatConfig.attachmentsEnabled,
      isRecording: _isRecording,
      hasPendingRecording: _pendingRecordingPath != null,
      recordingController: widget.recordingController,
      textController: textInputMessageController,
      focusNode: _textInputFocusNode,
      volumeStream: _volumeStream ?? Stream.empty(),
      timerText: _formatRecordingTime(
        widget.recordingController.recordingDurationMs,
      ),
      onPickFile: () async {
        widget.recordingController.cancel();
        try {
          final result = await FilePicker.platform.pickFiles(
            allowMultiple: true,
          );
          if (result != null && result.files.isNotEmpty) {
            final chatService = widget.chatService;

            // Get optional message text from input
            final messageText = textInputMessageController.text.trim();

            // Send all selected files as a single message with multiple
            // attachments (fire and forget - don't await).
            chatService
                .sendFiles(
                  channelId: widget.channelId,
                  files: result.files.map((f) => f.xFile).toList(),
                  messageText: messageText.isNotEmpty ? messageText : null,
                )
                .then((_) {
                  // Files sent successfully
                  textInputMessageController.clear();
                })
                .catchError((e) {
                  widget.chatConfig.logger.e(
                    'Error sending files',
                    error: e,
                  );
                });

            // Return to chat immediately
            widget.onMessageSent();
          }
        } catch (e) {
          widget.chatConfig.logger.e('Error picking file', error: e);
        }
      },
      onPickImage: () async {
        widget.recordingController.cancel();
        // Capture the messenger before any await so we can show a snackbar
        // after the async pick without crossing an async gap.
        final messenger = ScaffoldMessenger.of(context);
        try {
          final pickedFiles = await _imagePicker.pickMultipleMedia();
          if (pickedFiles.isNotEmpty) {
            final chatService = widget.chatService;

            // Get optional message text from input
            final messageText = textInputMessageController.text.trim();

            var rejectedCount = 0;
            final media = <MediaAttachment>[];

            // Classify each picked file as image or video. Only images and
            // videos are allowed through the image button; all other file
            // types must go through the "Add File" button.
            for (final pickedFile in pickedFiles) {
              final mimeType = lookupMimeType(pickedFile.path);
              final isImage = mimeType?.startsWith('image/') == true;
              final isVideo = mimeType?.startsWith('video/') == true;

              if (!isImage && !isVideo) {
                widget.chatConfig.logger.w(
                  'Rejected non-media file picked via image button: '
                  '${pickedFile.name} (mime: $mimeType)',
                );
                rejectedCount++;
                continue;
              }

              media.add(
                MediaAttachment(
                  file: pickedFile,
                  isVideo: isVideo,
                  imageWidth: 1080,
                  imageHeight: 1080,
                ),
              );
            }

            // When the plan allows it and the pick is a single image, route
            // it through the pre-send editor before sending.
            if (ChatCapabilities.current.value.photoEdit &&
                media.length == 1 &&
                !media.first.isVideo) {
              final edited = await _maybeEditPhoto(media.first.file);
              if (edited == null) return; // cancelled in the editor
              media[0] = MediaAttachment(
                file: edited,
                isVideo: false,
                imageWidth: 1080,
                imageHeight: 1080,
              );
            }

            // Send all media as a single message with multiple attachments
            // (fire and forget - don't await).
            if (media.isNotEmpty) {
              chatService
                  .sendMedia(
                    channelId: widget.channelId,
                    media: media,
                    messageText: messageText.isNotEmpty ? messageText : null,
                  )
                  .then((_) {
                    // Media sent successfully
                    textInputMessageController.clear();
                  })
                  .catchError((e) {
                    widget.chatConfig.logger.e(
                      'Error sending media',
                      error: e,
                    );
                  });
            }

            // Notify the user if some files were rejected as non-media
            if (rejectedCount > 0) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    '$rejectedCount file(s) were not images or videos and '
                    'were skipped. Use "Add File" for other file types.',
                  ),
                ),
              );
            }

            // Return to chat immediately
            widget.onMessageSent();
          }
        } catch (e) {
          widget.chatConfig.logger.e(
            'Error picking image or video from gallery',
            error: e,
          );
        }
      },
      onTakePhoto: () async {
        widget.recordingController.cancel();
        try {
          final photo = await _imagePicker.pickImage(
            source: ImageSource.camera,
          );
          if (photo != null) {
            final edited = await _maybeEditPhoto(photo);
            if (edited == null) return; // cancelled in the editor
            final chatService = widget.chatService;

            // Fire and forget - don't await
            chatService
                .sendImage(
                  channelId: widget.channelId,
                  imageFile: edited,
                  imageWidth: 1080,
                  imageHeight: 1080,
                )
                .then((_) {
                  // Photo sent successfully
                })
                .catchError((e) {
                  widget.chatConfig.logger.e('Error sending photo', error: e);
                });

            // Return to chat immediately
            widget.onMessageSent();
          } else {
            widget.chatConfig.logger.d(
              'User canceled taking photo with camera',
            );
          }
        } catch (e) {
          widget.chatConfig.logger.e(
            'Error taking photo with camera',
            error: e,
          );
        }
      },
      onPickLocation: () async {
        widget.recordingController.cancel();

        // Show the confirmation dialog immediately so the user isn't left
        // waiting. The dialog resolves the current position in the background,
        // downloads the preview PNG once, and returns it on confirm together
        // with the preview bytes (or null on cancel — bytes are discarded).
        final result = await SendLocationDialog.show(
          context,
          chatService: widget.chatService,
          buildThumbnailUrl: _buildLocationThumbnailUrl,
          chatConfig: widget.chatConfig,
        );

        if (result == null || !mounted) return;
        final position = result.position;

        final chatService = widget.chatService;
        chatService
            .sendLocation(
              channelId: widget.channelId,
              latitude: position.latitude,
              longitude: position.longitude,
              // Reuse the bytes downloaded for the dialog preview — no second
              // download. The service uploads them and the buffer is then
              // garbage-collected.
              thumbnailBytes: result.thumbnailBytes,
            )
            .then((_) {
              // Location sent successfully
            })
            .catchError((e) {
              widget.chatConfig.logger.e('Error sending location', error: e);
            });

        widget.onMessageSent();
      },
      onTextFocusOut: () => _textInputFocusNode.unfocus(),
      recordCallbacks: RecordButtonCallbacks(
        onRecordingComplete: (filePath, durationMs) async {
          widget.chatConfig.logger.d(
            'onRecordingComplete: filePath=$filePath, durationMs=$durationMs, sendRequested=${widget.recordingController.sendRequested}',
          );
          // Timer is managed by recordingController, no need to cancel here

          // Check if this was triggered by send button press (sendRequested flag)
          // vs automatic completion
          final shouldSendImmediately =
              widget.recordingController.sendRequested;

          if (shouldSendImmediately) {
            // Send button was pressed: send immediately (fire and forget)
            widget.chatConfig.logger.d(
              'Sending voice message via chatService',
            );
            final chatService = widget.chatService;
            // Don't await - let chat service handle the message state independently
            chatService
                .sendVoiceRecording(
                  channelId: widget.channelId,
                  filePath: filePath,
                  durationMilliseconds: durationMs,
                )
                .then((_) {
                  widget.chatConfig.logger.i('Voice message sent successfully');
                })
                .catchError((e) {
                  widget.chatConfig.logger.e(
                    'Error sending audio message',
                    error: e,
                  );
                });

            // Reset button state immediately
            setState(() {
              _isRecording = false;
            });
            widget.onMessageSent();
          } else {
            // Recording completed without send button: store for later sending
            setState(() {
              _isRecording = false;
              _pendingRecordingPath = filePath;
              _pendingRecordingDurationMs = durationMs;
            });
          }
        },
        onRecordingStart: _handleRecordingStart,
        onRecordingCancel: _handleRecordingCancel,
      ),
      getVolumeStream: () => _volumeStream ?? Stream.empty(),
      hasPermission: widget.hasPermission,
      requestPermission: widget.requestPermission,
      logger: widget.chatConfig.logger,
      onSendMessage: () async {
        // Handle tap mode: request the recording button to stop and send
        if (widget.recordingController.isTapMode) {
          widget.recordingController.onSendButtonPressed();
          return;
        }

        // Check if there's a pending recording to send (hold mode)
        if (_pendingRecordingPath != null &&
            _pendingRecordingDurationMs != null) {
          try {
            final chatService = widget.chatService;
            await chatService.sendVoiceRecording(
              channelId: widget.channelId,
              filePath: _pendingRecordingPath!,
              durationMilliseconds: _pendingRecordingDurationMs!,
            );
            // Clear pending recording and reset state
            setState(() {
              _isRecording = false;
              _pendingRecordingPath = null;
              _pendingRecordingDurationMs = null;
            });
          } catch (e) {
            widget.chatConfig.logger.e('Error sending audio message', error: e);
          }
          widget.onMessageSent();
          return;
        }

        final messageText = textInputMessageController.text.trim();
        if (messageText.isNotEmpty) {
          // Get ChatService from Get and send message
          final chatService = widget.chatService;
          chatService.sendMessage(
            channelId: widget.channelId,
            messageText: messageText,
          );
          textInputMessageController.clear();
          widget.onMessageSent();
        }
      },
    );
  }

  /// Build the raw URL for the server-provided location thumbnail PNG.
  /// This is used only for the confirmation dialog preview; the thumbnail is
  /// not uploaded/cached to the storage service until the user sends.
  String _buildLocationThumbnailUrl(double latitude, double longitude) {
    final base = widget.chatConfig.baseUrl;
    if (base.isEmpty) return '';
    final uri = Uri.parse('$base/chat/location/get-thumbnail').replace(
      queryParameters: {
        'lat': latitude.toString(),
        'lon': longitude.toString(),
      },
    );
    return uri.toString();
  }
}
