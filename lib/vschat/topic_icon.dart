import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'phosphor_glyphs.g.dart';
import 'vs_chat.dart';

/// A chat topic's icon, resolved from the host's `icon_render`. Richest first:
/// the host's own 3D artwork for the icon's `asset_name` when it has some (only
/// the host app bundles it, so it is asked through `VSChatOptions.topicArtwork`);
/// then an uploaded picture; then a Phosphor glyph from the bundled font, the
/// floor every icon can draw. The two web surfaces have no 3D art, so they stop
/// at the picture-or-glyph pair; here it sits on top.
///
/// Falls back to [fallback] - the caller's own default - when the topic chose
/// no icon, or named a glyph this font set does not carry. It never invents a
/// default of its own, so a topic with no icon looks the way the list looked
/// before icons existed.
///
/// The stored glyph is a camelCase Phosphor name ("handCoins"), which is also
/// the font's own identifier, so it resolves directly - no kebab transform, the
/// one the web surface needs only because it keys a CSS class.
class TopicIcon extends StatelessWidget {
  const TopicIcon({
    super.key,
    required this.iconRender,
    required this.fallback,
    required this.color,
    this.size = 24,
  });

  /// The host's resolved icon, or null when the topic chose none.
  final Map<String, dynamic>? iconRender;
  final IconData fallback;
  final Color color;
  final double size;

  static int? _glyphCodepoint(String? name) {
    if (name == null || name.isEmpty) return null;
    return kPhosphorRegularCodepoints[name];
  }

  @override
  Widget build(BuildContext context) {
    final ir = iconRender;

    // The host's 3D artwork, when it recognises the icon's asset_name.
    final asset = ir?['asset_name']?.toString();
    if (asset != null && asset.isNotEmpty) {
      final art = VSChat.options.topicArtwork?.call(asset, size);
      if (art != null) return art;
    }

    final url = ir?['image_url']?.toString();
    if (url != null && url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: CachedNetworkImage(
          imageUrl: url,
          width: size,
          height: size,
          fit: BoxFit.contain,
          errorWidget: (_, _, _) => Icon(fallback, color: color, size: size),
        ),
      );
    }
    final glyphCodepoint = _glyphCodepoint(ir?['glyph']?.toString());
    if (glyphCodepoint == null) {
      return Icon(fallback, color: color, size: size);
    }
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          String.fromCharCode(glyphCodepoint),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: color,
            fontFamily: 'packages/phosphor_flutter/PhosphorRegular',
            fontSize: size,
            height: 1,
          ),
        ),
      ),
    );
  }
}
