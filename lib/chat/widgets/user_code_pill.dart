import 'package:flutter/material.dart';

/// A person's chat code (their `official_code`) as a small tinted pill, shown
/// beside their name so two people who share a display name stay apart.
///
/// Renders nothing when the code is empty or is just the name again - a pill
/// that repeats the name beside it says nothing.
///
/// Deliberately free of `flutter_screenutil`: the roster page that uses it
/// does not scale, so the caller passes the size it wants.
class UserCodePill extends StatelessWidget {
  const UserCodePill({
    super.key,
    required this.code,
    required this.color,
    this.name,
    this.fontSize = 11,
    this.maxWidth = 160,
  });

  /// The code to show, e.g. `admin-2748`.
  final String code;

  /// The tint: the sender's colour in a room, the room's accent in a roster.
  final Color color;

  /// The name the pill sits beside; a code equal to it is not drawn.
  final String? name;

  final double fontSize;

  /// A ceiling on the pill's width, so a long code ellipsises instead of
  /// pushing the name it sits beside out of the row.
  final double maxWidth;

  /// TEMPORARILY ON to check the pill against real data. The host does not
  /// send a usable `official_code` on messages yet, so this may show the chat
  /// user id - flip back to false once the check is done.
  static const bool enabled = true;

  /// Whether [code] adds anything beside [name].
  static bool visible(String? code, [String? name]) {
    if (!enabled) return false;
    final c = code?.trim() ?? '';
    return c.isNotEmpty && c != name?.trim();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible(code, name)) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Text(
          code.trim(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: fontSize, color: color, height: 1.3),
        ),
      ),
    );
  }
}
