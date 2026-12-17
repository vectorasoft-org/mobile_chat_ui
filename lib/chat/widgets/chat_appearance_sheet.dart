import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../config/chat_appearance.dart';
import '../config/chat_capabilities.dart';
import '../config/chat_config.dart';
import '../config/chat_theme.dart';
import '../services/chat_localizations.dart';

/// The chat-screen styling picker. Device-local, applied live and persisted on
/// every change (no Apply button - a settings sheet, not a dialog). Each
/// section is shown only when the app's plan sells that capability
/// ([ChatCapabilities.current]); the server enforces nothing here because the
/// choice never leaves the device, but hiding a section a plan does not include
/// keeps the UI honest with what was sold.
class ChatAppearanceSheet extends StatefulWidget {
  const ChatAppearanceSheet({
    super.key,
    required this.theme,
    required this.config,
  });

  final ChatTheme theme;
  final ChatConfig config;

  /// Whether any appearance capability is on - whether the entry point should
  /// be offered at all.
  static bool anyEnabled(ChatCapabilities caps) =>
      caps.customBackground || caps.bubbleStyle || caps.customFont;

  static Future<void> show(
    BuildContext context, {
    required ChatTheme theme,
    required ChatConfig config,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ChatAppearanceSheet(theme: theme, config: config),
    );
  }

  @override
  State<ChatAppearanceSheet> createState() => _ChatAppearanceSheetState();
}

class _ChatAppearanceSheetState extends State<ChatAppearanceSheet> {
  late ChatAppearance _draft = ChatAppearance.current.value;
  final _picker = ImagePicker();

  ChatTheme get _theme => widget.theme;

  void _apply(ChatAppearance next) {
    setState(() => _draft = next);
    ChatAppearance.save(widget.config.storage, next);
  }

  String _t(String key) => ChatLocalizations.text(context, key);

  Future<void> _pickWallpaper() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (file == null) return;
      _apply(
        _draft.copyWith(
          backgroundKind: ChatBackgroundKind.image,
          backgroundImagePath: file.path,
          // A wallpaper replaces any preset; keeping the id would leave a
          // preset tile looking chosen behind the image.
          clearPreset: true,
        ),
      );
    } catch (e) {
      widget.config.logger.e('Wallpaper pick failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('appearanceImageError'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final caps = ChatCapabilities.current.value;
    final accent = _theme.primaryColor;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Grab handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 4),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
                child: Row(
                  children: [
                    Icon(Icons.palette_outlined, color: accent, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _t('appearanceTitle'),
                        style: TextStyle(
                          fontSize: 17.sp,
                          fontWeight: FontWeight.normal,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _draft.isDefault
                          ? null
                          : () => _apply(ChatAppearance.defaults),
                      style: TextButton.styleFrom(
                        textStyle: TextStyle(fontSize: 15.sp),
                      ),
                      child: Text(_t('appearanceReset')),
                    ),
                  ],
                ),
              ),

              if (caps.customBackground) ...[
                _sectionTitle(_t('appearanceBackground')),
                _backgroundRow(accent),
              ],
              if (caps.bubbleStyle) ...[
                _sectionTitle(_t('appearanceBubble')),
                _bubbleRow(accent),
              ],
              if (caps.customFont) ...[
                _sectionTitle(_t('appearanceFont')),
                _fontStyleRow(accent),
                _fontSizeRow(accent),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 14.sp,
        fontWeight: FontWeight.normal,
        color: Colors.grey[600],
        letterSpacing: 0.3,
      ),
    ),
  );

  // ===== background =====

  /// The preset the canvas is actually painted from, or null when it is not
  /// painted from one (Default, a wallpaper, or an id that matches nothing -
  /// the room falls back to the themed colour in that last case, so Default
  /// is the honest tile to light).
  ChatBackgroundPreset? get _activePreset {
    if (_draft.backgroundKind != ChatBackgroundKind.solid &&
        _draft.backgroundKind != ChatBackgroundKind.gradient) {
      return null;
    }
    for (final p in kChatBackgroundPresets) {
      if (p.id == _draft.backgroundPresetId) return p;
    }
    return null;
  }

  Widget _backgroundRow(Color accent) {
    final active = _activePreset;
    final tiles = <Widget>[
      // Themed default
      _bgTile(
        selected:
            active == null && _draft.backgroundKind != ChatBackgroundKind.image,
        label: _t('bgThemed'),
        onTap: () => _apply(
          _draft.copyWith(
            backgroundKind: ChatBackgroundKind.themed,
            // Drop the preset too: leaving it set made the last preset tile
            // stay lit beside Default, so two tiles read as selected.
            clearPreset: true,
            clearImage: true,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color.lerp(Colors.white, accent, 0.10),
          ),
        ),
      ),
      // Presets
      for (final p in kChatBackgroundPresets)
        _bgTile(
          // A preset is only the active choice when the canvas is actually
          // painted from one - never while Default or a wallpaper is on.
          selected: active?.id == p.id,
          label: _t(p.labelKey),
          onTap: () => _apply(
            _draft.copyWith(
              backgroundKind: p.kind,
              backgroundPresetId: p.id,
              clearImage: true,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.colors.length == 1 ? p.colors.first : null,
              gradient: p.colors.length > 1
                  ? LinearGradient(
                      colors: p.colors,
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    )
                  : null,
            ),
          ),
        ),
      // Image / wallpaper upload
      _bgTile(
        selected: _draft.backgroundKind == ChatBackgroundKind.image,
        label: _t('bgImage'),
        onTap: _pickWallpaper,
        child:
            _draft.backgroundKind == ChatBackgroundKind.image &&
                _draft.backgroundImagePath != null
            ? Image.file(
                File(_draft.backgroundImagePath!),
                fit: BoxFit.cover,
                errorBuilder: (_, e, s) => _addWallpaperTile(accent),
              )
            : _addWallpaperTile(accent),
      ),
    ];

    return SizedBox(
      height: 96,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: tiles,
      ),
    );
  }

  Widget _addWallpaperTile(Color accent) => Container(
    color: Color.lerp(Colors.white, accent, 0.06),
    child: Icon(Icons.add_photo_alternate_outlined, color: accent, size: 24),
  );

  Widget _bgTile({
    required bool selected,
    required String label,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: onTap,
            child: Container(
              width: 56,
              height: 56,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? _theme.primaryColor : Colors.grey.shade300,
                  width: selected ? 2.4 : 1,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child,
                  if (selected)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: _theme.primaryColor,
                          shape: BoxShape.circle,
                        ),
                        padding: const EdgeInsets.all(1),
                        child: const Icon(
                          Icons.check,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 60,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.sp, color: Colors.grey[700]),
            ),
          ),
        ],
      ),
    );
  }

  // ===== bubble style =====

  Widget _bubbleRow(Color accent) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: _bubbleOption(
              style: ChatBubbleStyle.classic,
              label: _t('bubbleClassic'),
              accent: accent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _bubbleOption(
              style: ChatBubbleStyle.floating,
              label: _t('bubbleFloating'),
              accent: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubbleOption({
    required ChatBubbleStyle style,
    required String label,
    required Color accent,
  }) {
    final selected = _draft.bubbleStyle == style;
    final floating = style == ChatBubbleStyle.floating;
    return GestureDetector(
      onTap: () => _apply(_draft.copyWith(bubbleStyle: style)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
        decoration: BoxDecoration(
          color: Color.lerp(Colors.white, accent, 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : Colors.grey.shade300,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            // A tiny mock bubble that reflects the style.
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                height: 18,
                width: 72,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(floating ? 16 : 8),
                  boxShadow: floating
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                height: 18,
                width: 56,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(floating ? 16 : 8),
                  border: Border.all(color: Colors.grey.shade300, width: 0.5),
                  boxShadow: floating
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: selected ? FontWeight.normal : FontWeight.w400,
                color: selected ? accent : Colors.grey[700],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===== font =====

  Widget _fontStyleRow(Color accent) {
    const options = [
      (ChatFontStyle.system, 'fontSystem'),
      (ChatFontStyle.rounded, 'fontRounded'),
      (ChatFontStyle.serif, 'fontSerif'),
      (ChatFontStyle.mono, 'fontMono'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (style, key) in options)
            ChoiceChip(
              label: Text(
                _t(key),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontFamily: ChatAppearance(fontStyle: style).fontFamily,
                ),
              ),
              selected: _draft.fontStyle == style,
              selectedColor: accent.withValues(alpha: 0.15),
              onSelected: (_) => _apply(_draft.copyWith(fontStyle: style)),
            ),
        ],
      ),
    );
  }

  Widget _fontSizeRow(Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Text(
            'A',
            style: TextStyle(fontSize: 13.sp, color: Colors.grey[600]),
          ),
          Expanded(
            child: Slider(
              value: _draft.clampedScale,
              min: ChatAppearance.fontScaleMin,
              max: ChatAppearance.fontScaleMax,
              // 0.05 steps, so 100% is a stop of its own. With 5 divisions the
              // stops were 85/95/105/115/125/135 and the thumb snapped 100%
              // up to 105% the moment the sheet opened.
              divisions: 10,
              activeColor: accent,
              label: '${(_draft.clampedScale * 100).round()}%',
              onChanged: (v) => _apply(_draft.copyWith(fontScale: v)),
            ),
          ),
          Text(
            'A',
            style: TextStyle(fontSize: 22.sp, color: Colors.grey[800]),
          ),
        ],
      ),
    );
  }
}
