import 'dart:convert';
import 'package:flutter/material.dart';

import '../storage/api/chat_storage_adapter.dart';

/// How the message canvas is painted behind the bubbles.
///
/// `themed` is the product default - the pale tint of the room's theme colour,
/// exactly what shipped before this feature. Everything else is the user's own
/// choice, gated on the `custom_background` capability.
enum ChatBackgroundKind { themed, solid, gradient, image }

/// How a message bubble is drawn.
///
/// `classic` is the shipped look (flat card, hairline border). `floating`
/// lifts each bubble with a soft shadow and a rounder corner - our own take on
/// the "floating messages" idea, not a copy of any one app. Gated on
/// `bubble_style`.
enum ChatBubbleStyle { classic, floating }

/// The reading typeface family. `system` keeps the app's inherited font, which
/// is the Khmer-capable stack - never swap that blindly (see the Khmer-font
/// hazard). The alternatives set a Latin family but always fall back to the
/// inherited font for glyphs they lack, so Khmer text never breaks.
enum ChatFontStyle { system, rounded, serif, mono }

/// A named preset the user can pick without opening the full picker: a solid
/// colour or a two-stop gradient. Image wallpapers are the user's own files.
@immutable
class ChatBackgroundPreset {
  final String id;
  final String labelKey; // ChatLocalizations key
  final ChatBackgroundKind kind;
  final List<Color> colors; // 1 for solid, 2 for gradient

  const ChatBackgroundPreset({
    required this.id,
    required this.labelKey,
    required this.kind,
    required this.colors,
  });
}

/// The built-in wallpaper presets. Deliberately soft and low-contrast so dark
/// bubble text stays readable on top - a chat canvas, not a hero image.
const List<ChatBackgroundPreset> kChatBackgroundPresets = [
  ChatBackgroundPreset(
    id: 'paper',
    labelKey: 'bgPaper',
    kind: ChatBackgroundKind.solid,
    colors: [Color(0xFFF4F1EC)],
  ),
  ChatBackgroundPreset(
    id: 'slate',
    labelKey: 'bgSlate',
    kind: ChatBackgroundKind.solid,
    colors: [Color(0xFFEBEEF3)],
  ),
  ChatBackgroundPreset(
    id: 'mint',
    labelKey: 'bgMint',
    kind: ChatBackgroundKind.gradient,
    colors: [Color(0xFFE8F5EC), Color(0xFFF4FBF6)],
  ),
  ChatBackgroundPreset(
    id: 'dawn',
    labelKey: 'bgDawn',
    kind: ChatBackgroundKind.gradient,
    colors: [Color(0xFFFDEFEF), Color(0xFFF6F0FB)],
  ),
  ChatBackgroundPreset(
    id: 'dusk',
    labelKey: 'bgDusk',
    kind: ChatBackgroundKind.gradient,
    colors: [Color(0xFFEAF0FB), Color(0xFFF6F8FD)],
  ),
];

/// The user's personal chat-screen styling. This is their OWN choice and lives
/// on THEIR device (persisted through [ChatStorageAdapter]) - the server sells
/// the CAPABILITY to restyle (the `custom_background` / `bubble_style` /
/// `custom_font` plan features), never the choice itself.
///
/// Mirrors the [ChatCapabilities] pattern: one process-wide [current] notifier,
/// widgets listen, a save pushes the next value and persists it.
@immutable
class ChatAppearance {
  final ChatBackgroundKind backgroundKind;

  /// For [ChatBackgroundKind.solid] / [ChatBackgroundKind.gradient]: the preset
  /// id (see [kChatBackgroundPresets]). Empty otherwise.
  final String backgroundPresetId;

  /// For [ChatBackgroundKind.image]: an absolute path to a file on THIS device.
  /// Never leaves the device.
  final String? backgroundImagePath;

  final ChatBubbleStyle bubbleStyle;
  final ChatFontStyle fontStyle;

  /// Multiplies every message font size. Clamped to [fontScaleMin]..[fontScaleMax].
  final double fontScale;

  static const double fontScaleMin = 0.85;
  static const double fontScaleMax = 1.35;

  const ChatAppearance({
    this.backgroundKind = ChatBackgroundKind.themed,
    this.backgroundPresetId = '',
    this.backgroundImagePath,
    this.bubbleStyle = ChatBubbleStyle.classic,
    this.fontStyle = ChatFontStyle.system,
    this.fontScale = 1.0,
  });

  /// The product default - identical to what shipped before this feature, so a
  /// user who never opens the picker sees no change at all.
  static const defaults = ChatAppearance();

  bool get isDefault => this == defaults;

  double get clampedScale =>
      fontScale.clamp(fontScaleMin, fontScaleMax).toDouble();

  /// The Latin family for [fontStyle], or null for the inherited system font.
  /// Always paired with a fallback to the inherited font so Khmer still draws.
  String? get fontFamily {
    switch (fontStyle) {
      case ChatFontStyle.system:
        return null;
      case ChatFontStyle.rounded:
        // Built into iOS; Android falls back to its own via fontFamilyFallback.
        return '.SF Pro Rounded';
      case ChatFontStyle.serif:
        return 'serif';
      case ChatFontStyle.mono:
        return 'monospace';
    }
  }

  ChatAppearance copyWith({
    ChatBackgroundKind? backgroundKind,
    String? backgroundPresetId,
    String? backgroundImagePath,
    bool clearImage = false,
    bool clearPreset = false,
    ChatBubbleStyle? bubbleStyle,
    ChatFontStyle? fontStyle,
    double? fontScale,
  }) {
    return ChatAppearance(
      backgroundKind: backgroundKind ?? this.backgroundKind,
      backgroundPresetId: clearPreset
          ? ''
          : (backgroundPresetId ?? this.backgroundPresetId),
      backgroundImagePath: clearImage
          ? null
          : (backgroundImagePath ?? this.backgroundImagePath),
      bubbleStyle: bubbleStyle ?? this.bubbleStyle,
      fontStyle: fontStyle ?? this.fontStyle,
      fontScale: fontScale ?? this.fontScale,
    );
  }

  Map<String, dynamic> toJson() => {
    'backgroundKind': backgroundKind.name,
    'backgroundPresetId': backgroundPresetId,
    'backgroundImagePath': backgroundImagePath,
    'bubbleStyle': bubbleStyle.name,
    'fontStyle': fontStyle.name,
    'fontScale': fontScale,
  };

  /// Tolerant: anything missing or mistyped falls back to the default, so a
  /// half-written or older blob never throws.
  factory ChatAppearance.fromJson(Object? json) {
    if (json is! Map) return defaults;
    T pick<T>(Iterable<T> values, Object? name, T fallback) {
      for (final v in values) {
        if ((v as Enum).name == name) return v;
      }
      return fallback;
    }

    final scale = json['fontScale'];
    return ChatAppearance(
      backgroundKind: pick(
        ChatBackgroundKind.values,
        json['backgroundKind'],
        ChatBackgroundKind.themed,
      ),
      backgroundPresetId: json['backgroundPresetId']?.toString() ?? '',
      backgroundImagePath:
          (json['backgroundImagePath'] as String?)?.trim().isEmpty ?? true
          ? null
          : json['backgroundImagePath'] as String,
      bubbleStyle: pick(
        ChatBubbleStyle.values,
        json['bubbleStyle'],
        ChatBubbleStyle.classic,
      ),
      fontStyle: pick(
        ChatFontStyle.values,
        json['fontStyle'],
        ChatFontStyle.system,
      ),
      fontScale: scale is num
          ? scale.toDouble().clamp(fontScaleMin, fontScaleMax).toDouble()
          : 1.0,
    );
  }

  // ===== process-wide state + persistence =====

  static const String storageKey = 'chatAppearance';

  /// The appearance in force for this process. Widgets listen; a save updates it.
  static final ValueNotifier<ChatAppearance> current =
      ValueNotifier<ChatAppearance>(defaults);

  /// Read the saved choice into [current]. Call once when the chat opens.
  static void load(ChatStorageAdapter storage) {
    try {
      final raw = storage.getString(storageKey);
      if (raw == null || raw.isEmpty) {
        current.value = defaults;
        return;
      }
      current.value = ChatAppearance.fromJson(jsonDecode(raw));
    } catch (_) {
      current.value = defaults;
    }
  }

  /// Persist and broadcast a new choice.
  static void save(ChatStorageAdapter storage, ChatAppearance next) {
    current.value = next;
    try {
      storage.setString(storageKey, jsonEncode(next.toJson()));
    } catch (_) {
      // A failed write only loses persistence, not the live choice.
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ChatAppearance &&
      other.backgroundKind == backgroundKind &&
      other.backgroundPresetId == backgroundPresetId &&
      other.backgroundImagePath == backgroundImagePath &&
      other.bubbleStyle == bubbleStyle &&
      other.fontStyle == fontStyle &&
      other.fontScale == fontScale;

  @override
  int get hashCode => Object.hash(
    backgroundKind,
    backgroundPresetId,
    backgroundImagePath,
    bubbleStyle,
    fontStyle,
    fontScale,
  );
}
