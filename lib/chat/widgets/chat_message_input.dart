import 'package:flutter/material.dart';
import '../config/chat_capabilities.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../config/chat_theme_provider.dart';
import '../services/chat_localizations.dart';
import 'chat_input_actions.dart';

class ChatMessageInput extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onTapOutside;

  const ChatMessageInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onTapOutside,
  });

  @override
  State<ChatMessageInput> createState() => _ChatMessageInputState();
}

class _ChatMessageInputState extends State<ChatMessageInput> {
  late FocusNode _internalFocusNode;

  @override
  void initState() {
    super.initState();
    _internalFocusNode = widget.focusNode;
    _internalFocusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _internalFocusNode.removeListener(_onFocusChange);
    super.dispose();
  }

  void _onFocusChange() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeProvider.of(context);
    final focused = widget.focusNode.hasFocus;
    // A capsule, not a box: the field reads as one soft surface on the bar and
    // keeps the same rhythm as the controls beside it.
    OutlineInputBorder capsule(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: BorderSide(color: color, width: width),
        );
    return TextField(
      focusNode: widget.focusNode,
      controller: widget.controller,
      minLines: 1,
      maxLines: 5,
      textCapitalization: TextCapitalization.sentences,
      // The plan's message_max_len, counted in code points like the server does.
      inputFormatters: [
        if (ChatCapabilities.current.value.messageMaxLen > 0)
          _RuneLimit(ChatCapabilities.current.value.messageMaxLen),
      ],
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      cursorColor: theme.primaryColor,
      cursorWidth: 1.6,
      cursorRadius: const Radius.circular(2),
      style: TextStyle(fontSize: 16.sp, height: 1.35, color: theme.inputText),
      onTapOutside: (_) => widget.onTapOutside(),
      decoration: InputDecoration(
        isDense: true,
        hintText: ChatLocalizations.inputHint(context),
        hintStyle:
            TextStyle(fontSize: 16.sp, height: 1.35, color: theme.inputHint),
        filled: true,
        fillColor: focused ? theme.inputBarBackground : theme.inputFieldFill,
        // One line of text makes the capsule exactly as tall as the 44pt
        // controls beside it, so the bottom-aligned bar shares one centre
        // line (a fixed 11pt left it ~2pt short). It grows from there.
        contentPadding: EdgeInsets.symmetric(
          horizontal: 16.0,
          vertical: ((ChatInputMetrics.control - 16.sp * 1.35) / 2)
              .clamp(6.0, 16.0),
        ),
        border: capsule(Colors.transparent, 1),
        enabledBorder: capsule(Colors.transparent, 1),
        focusedBorder: capsule(theme.inputBorderFocused, 1.5),
      ),
    );
  }
}

/// Caps input at [max] code points - the unit chat-service counts - rather
/// than grapheme clusters, so a Khmer message cannot pass the field and then
/// be refused by the server.
class _RuneLimit extends TextInputFormatter {
  final int max;
  const _RuneLimit(this.max);

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue next) {
    if (next.text.runes.length <= max) return next;
    return old;
  }
}
