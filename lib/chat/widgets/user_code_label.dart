import 'package:flutter/material.dart';

/// A person's chat code (their `official_code`) as a small black line under
/// their name, so two people who share a display name stay apart without the
/// code competing with the name for attention.
///
/// Renders nothing when the code is empty or is just the name again - a code
/// that repeats the name says nothing.
///
/// Deliberately free of `flutter_screenutil`: the roster page that uses it
/// does not scale, so the caller passes the size it wants.
class UserCodeLabel extends StatelessWidget {
  const UserCodeLabel({
    super.key,
    required this.code,
    this.name,
    this.fontSize = 11,
    this.color = Colors.black87,
    this.maxWidth = 200,
  });

  /// The code to show, e.g. `admin-2748`.
  final String code;

  /// The name the code belongs to; a code equal to it is not drawn.
  final String? name;

  final double fontSize;

  /// Black by default: the code is a plain fact under the name, not a badge.
  final Color color;

  /// A ceiling on the code's width, so a long one ellipsises instead of
  /// stretching the bubble.
  final double maxWidth;

  /// OFF for now: the host does not send a usable `official_code` on messages
  /// yet, so the label would show the chat user id instead. Flip to true once
  /// the roster carries the code - every call site already passes it.
  static const bool enabled = false;

  /// Whether [code] adds anything beside [name].
  static bool visible(String? code, [String? name]) {
    if (!enabled) return false;
    final c = code?.trim() ?? '';
    return c.isNotEmpty && c != name?.trim();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible(code, name)) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Text(
        code.trim(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: fontSize, color: color, height: 1.25),
      ),
    );
  }
}
