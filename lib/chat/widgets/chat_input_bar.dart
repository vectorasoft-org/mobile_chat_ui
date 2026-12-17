import 'package:flutter/material.dart';
import '../config/chat_capabilities.dart';
import 'chat_input_actions.dart';
import 'chat_input_content.dart';
import 'record_button_v2.dart';
import '../controllers/recording_controller.dart';
import '../config/chat_logger.dart';

class ChatInputBar extends StatelessWidget {
  final bool isRecording;
  final bool hasPendingRecording;
  final RecordingController recordingController;
  final TextEditingController textController;
  final FocusNode focusNode;
  final Stream<double> volumeStream;
  final String timerText;
  final VoidCallback onPickFile;
  final VoidCallback onPickImage;
  final VoidCallback onTakePhoto;
  final VoidCallback onPickLocation;
  final VoidCallback onTextFocusOut;
  final RecordButtonCallbacks recordCallbacks;
  final Stream<double> Function() getVolumeStream;
  final Future<bool> Function() hasPermission;
  final Future<bool> Function() requestPermission;
  final ChatLogger logger;
  final VoidCallback? onSendMessage;

  /// True while a photo is staged (an editable thumbnail above the composer)
  /// but not yet sent, so the Send button shows and stays enabled for it.
  final bool hasPendingImage;

  /// Text only when false (see ChatConfig.attachmentsEnabled).
  final bool attachmentsEnabled;

  const ChatInputBar({
    super.key,
    required this.isRecording,
    this.hasPendingRecording = false,
    required this.recordingController,
    required this.textController,
    required this.focusNode,
    required this.volumeStream,
    required this.timerText,
    required this.onPickFile,
    required this.onPickImage,
    required this.onTakePhoto,
    required this.onPickLocation,
    required this.onTextFocusOut,
    required this.recordCallbacks,
    required this.getVolumeStream,
    required this.hasPermission,
    required this.requestPermission,
    required this.logger,
    required this.onSendMessage,
    this.hasPendingImage = false,
    this.attachmentsEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    // One source of truth for what the bar offers: an empty field offers
    // voice, a field with text offers send. Nothing swaps on focus, so the
    // row never jumps while the keyboard opens.
    return ValueListenableBuilder<ChatCapabilities>(
      valueListenable: ChatCapabilities.current,
      builder: (context, caps, _) => _bar(context, caps),
    );
  }

  /// [attachmentsEnabled] is the HOST's switch (a visitor has no upload route);
  /// the plan can only narrow it further, never widen it.
  Widget _bar(BuildContext context, ChatCapabilities caps) {
    final showPlus = attachmentsEnabled && caps.anyAttachmentKind;
    final micAllowed = attachmentsEnabled && caps.voiceMessages;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: textController,
      builder: (context, value, _) {
        final hasText = value.text.trim().isNotEmpty;
        final busyRecording = isRecording || hasPendingRecording;
        final showSend =
            hasText || busyRecording || !micAllowed || hasPendingImage;
        final showMic =
            micAllowed && (!hasText || busyRecording) && !hasPendingImage;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (showPlus)
              ChatInputActions(
                allowMedia: caps.attachments,
                allowLocation: caps.location,
                onPickFile: onPickFile,
                onPickImage: onPickImage,
                onTakePhoto: onTakePhoto,
                onPickLocation: onPickLocation,
              )
            else
              const SizedBox(width: ChatInputMetrics.gap),
            const SizedBox(width: ChatInputMetrics.gap),
            ChatInputContent(
              isRecording: isRecording,
              textController: textController,
              focusNode: focusNode,
              volumeStream: volumeStream,
              timerText: timerText,
              onTextFocusOut: onTextFocusOut,
            ),
            const SizedBox(width: ChatInputMetrics.gap),
            if (showMic)
              RecordButtonV2(
                recordingController: recordingController,
                onRecordingComplete: (filePath, duration) =>
                    recordCallbacks.onRecordingComplete(filePath, duration),
                onRecordingStart: recordCallbacks.onRecordingStart,
                onRecordingCancel: recordCallbacks.onRecordingCancel,
                requestPermission: requestPermission,
                hasPermission: hasPermission,
                logger: logger,
              ),
            if (showSend)
              ListenableBuilder(
                listenable: recordingController,
                builder: (context, _) => ChatInputSendButton(
                  enabled:
                      (hasText ||
                          hasPendingRecording ||
                          isRecording ||
                          hasPendingImage) &&
                      !(recordingController.isHoldMode &&
                          !hasPendingRecording &&
                          !hasPendingImage),
                  onPressed: onSendMessage,
                ),
              ),
          ],
        );
      },
    );
  }
}
