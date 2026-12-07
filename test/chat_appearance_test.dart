// Chat appearance: the device-local styling the user picks (background, bubble
// style, font), gated on the plan capabilities. The CHOICE lives here; the plan
// only sells the CAPABILITY to make it.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/chat/config/chat_appearance.dart';
import 'package:vs_chat_flutter/chat/config/chat_capabilities.dart';
import 'package:vs_chat_flutter/chat/config/chat_config.dart';
import 'package:vs_chat_flutter/chat/config/chat_logger.dart';
import 'package:vs_chat_flutter/chat/config/chat_theme.dart';
import 'package:vs_chat_flutter/chat/config/chat_theme_provider.dart';
import 'package:vs_chat_flutter/chat/message_bubble.dart';
import 'package:vs_chat_flutter/chat/models.dart';
import 'package:vs_chat_flutter/chat/storage/api/chat_storage_adapter.dart';
import 'package:vs_chat_flutter/chat/widgets/chat_appearance_sheet.dart';

/// An in-memory store, so a save round-trips without SharedPreferences.
class _MemStore implements ChatStorageAdapter {
  final _m = <String, String>{};
  final _l = <String, List<String>>{};
  @override
  String? getString(String key) => _m[key];
  @override
  void setString(String key, String value) => _m[key] = value;
  @override
  List<String> getStringList(String key) => _l[key] ?? const [];
  @override
  void setStringList(String key, List<String> value) => _l[key] = value;
  @override
  void remove(String key) => _m.remove(key);
  @override
  void clear() {
    _m.clear();
    _l.clear();
  }
}

ChatConfig _config(ChatStorageAdapter storage) => ChatConfig(
  baseUrl: 'http://127.0.0.1:0',
  apiKey: 'x',
  socketBaseUrl: 'http://127.0.0.1:0',
  theme: ChatTheme.houExpress(),
  logger: ConsoleLogger(),
  storage: storage,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => ChatAppearance.current.value = ChatAppearance.defaults);

  group('model', () {
    test('default is inert (matches pre-feature behaviour)', () {
      const a = ChatAppearance.defaults;
      expect(a.backgroundKind, ChatBackgroundKind.themed);
      expect(a.bubbleStyle, ChatBubbleStyle.classic);
      expect(a.fontStyle, ChatFontStyle.system);
      expect(a.fontScale, 1.0);
      expect(a.isDefault, isTrue);
      expect(a.fontFamily, isNull); // system = inherited (Khmer-safe) font
    });

    test('toJson/fromJson round-trips', () {
      const a = ChatAppearance(
        backgroundKind: ChatBackgroundKind.gradient,
        backgroundPresetId: 'mint',
        bubbleStyle: ChatBubbleStyle.floating,
        fontStyle: ChatFontStyle.serif,
        fontScale: 1.2,
      );
      final back = ChatAppearance.fromJson(a.toJson());
      expect(back, a);
    });

    test('fromJson is tolerant of junk / missing / out-of-range', () {
      expect(ChatAppearance.fromJson(null), ChatAppearance.defaults);
      expect(ChatAppearance.fromJson('nope'), ChatAppearance.defaults);
      final a = ChatAppearance.fromJson({
        'backgroundKind': 'hologram',
        'bubbleStyle': 42,
        'fontStyle': null,
        'fontScale': 99,
      });
      expect(a.backgroundKind, ChatBackgroundKind.themed);
      expect(a.bubbleStyle, ChatBubbleStyle.classic);
      expect(a.fontStyle, ChatFontStyle.system);
      expect(a.fontScale, ChatAppearance.fontScaleMax); // clamped
    });

    test('a non-system font always keeps the inherited font as fallback', () {
      // The Khmer hazard: a Latin family must never be the ONLY family.
      for (final s in [
        ChatFontStyle.rounded,
        ChatFontStyle.serif,
        ChatFontStyle.mono,
      ]) {
        expect(ChatAppearance(fontStyle: s).fontFamily, isNotNull);
      }
    });

    test('save() broadcasts and persists; load() reads it back', () {
      final store = _MemStore();
      const next = ChatAppearance(
        backgroundKind: ChatBackgroundKind.solid,
        backgroundPresetId: 'paper',
      );
      ChatAppearance.save(store, next);
      expect(ChatAppearance.current.value, next);

      ChatAppearance.current.value = ChatAppearance.defaults; // reset live
      ChatAppearance.load(store);
      expect(ChatAppearance.current.value, next); // came from storage
    });
  });

  group('sheet gating', () {
    test('anyEnabled reflects the three keys', () {
      expect(
        ChatAppearanceSheet.anyEnabled(
          ChatCapabilities.fromJson({'plan': 'lite', 'features': {}}),
        ),
        isFalse,
      );
      expect(
        ChatAppearanceSheet.anyEnabled(
          ChatCapabilities.fromJson({
            'features': {'bubble_style': true},
          }),
        ),
        isTrue,
      );
    });

    Future<void> pumpSheet(WidgetTester tester, ChatCapabilities caps) async {
      ChatCapabilities.current.value = caps;
      addTearDown(
        () => ChatCapabilities.current.value = ChatCapabilities.legacy,
      );
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            // showModalBottomSheet provides the Material ancestor in the app;
            // a Scaffold stands in for it here.
            home: Scaffold(
              body: ChatAppearanceSheet(
                theme: ChatTheme.houExpress(),
                config: _config(_MemStore()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('premium shows all three sections', (tester) async {
      await pumpSheet(
        tester,
        ChatCapabilities.fromJson({
          'plan': 'premium',
          'features': {
            'custom_background': true,
            'bubble_style': true,
            'custom_font': true,
          },
        }),
      );
      expect(find.text('BACKGROUND'), findsOneWidget);
      expect(find.text('MESSAGE BUBBLES'), findsOneWidget);
      expect(find.text('TEXT'), findsOneWidget);
    });

    testWidgets('standard shows background only', (tester) async {
      await pumpSheet(
        tester,
        ChatCapabilities.fromJson({
          'plan': 'standard',
          'features': {'custom_background': true},
        }),
      );
      expect(find.text('BACKGROUND'), findsOneWidget);
      expect(find.text('MESSAGE BUBBLES'), findsNothing);
      expect(find.text('TEXT'), findsNothing);
    });

    // Exactly one background tile may read as chosen. Picking a preset then
    // Default used to leave the preset lit beside Default, because Default
    // never cleared the preset id.
    testWidgets('only one background tile is selected at a time', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        ChatCapabilities.fromJson({
          'plan': 'premium',
          'features': {'custom_background': true},
        }),
      );

      int selectedTiles() =>
          tester.widgetList<Container>(find.byType(Container)).where((c) {
            final d = c.decoration;
            return d is BoxDecoration &&
                d.border is Border &&
                (d.border as Border).top.width > 2;
          }).length;

      // The label sits under the tile, outside its GestureDetector: tap the
      // tile itself, not the text.
      Future<void> tapTile(String label) async {
        final column = find
            .ancestor(of: find.text(label), matching: find.byType(Column))
            .first;
        await tester.tap(
          find
              .descendant(of: column, matching: find.byType(GestureDetector))
              .first,
        );
        await tester.pumpAndSettle();
      }

      // Default is the only one lit on open.
      expect(selectedTiles(), 1);

      // Pick a preset: still exactly one.
      await tapTile('Mint');
      expect(selectedTiles(), 1);
      expect(ChatAppearance.current.value.backgroundPresetId, 'mint');

      // Back to Default: still exactly one, and the preset id is cleared.
      await tapTile('Default');
      expect(selectedTiles(), 1);
      expect(
        ChatAppearance.current.value.backgroundKind,
        ChatBackgroundKind.themed,
      );
      expect(ChatAppearance.current.value.backgroundPresetId, isEmpty);
    });
  });

  group('bubble rendering', () {
    Future<void> pumpBubble(WidgetTester tester, ChatAppearance a) async {
      ChatAppearance.current.value = a;
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            home: ChatThemeProvider(
              theme: ChatTheme.houExpress(),
              child: Scaffold(
                body: MessageBubble(
                  message: Message(
                    id: '1',
                    sender: 'me',
                    text: 'Hello សួស្ដី',
                    createdAt: DateTime.now().toIso8601String(),
                  ),
                  isSelf: true,
                  startsRun: true,
                  onAttachmentTap: (_, __) async {},
                  buildAttachmentWidget: (_, __, ___) =>
                      const SizedBox.shrink(),
                  onAttachmentLongPress: (_, __, ___) {},
                  onMessageLongPress: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('classic + default font builds without error', (tester) async {
      await pumpBubble(tester, ChatAppearance.defaults);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Hello'), findsOneWidget);
    });

    testWidgets('floating style adds a bubble shadow', (tester) async {
      await pumpBubble(
        tester,
        const ChatAppearance(bubbleStyle: ChatBubbleStyle.floating),
      );
      // The text bubble's BoxDecoration carries a boxShadow when floating.
      final withShadow = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) => c.decoration is BoxDecoration)
          .map((c) => c.decoration as BoxDecoration)
          .any((d) => (d.boxShadow?.isNotEmpty ?? false));
      expect(withShadow, isTrue);
    });

    testWidgets('font scale enlarges the message text', (tester) async {
      await pumpBubble(
        tester,
        const ChatAppearance(fontScale: ChatAppearance.fontScaleMax),
      );
      final text = tester.widget<Text>(find.textContaining('Hello'));
      // 16.sp at scale 1.0 is the baseline; max scale must be larger.
      expect(text.style!.fontSize! > 16, isTrue);
    });
  });

  group('font slider', () {
    // The slider used to have 5 divisions over 0.85..1.35, so its stops were
    // 85/95/105/115/125/135: 100% was not one of them and the thumb snapped
    // up to 105% as soon as the sheet opened.
    testWidgets('100% is a stop, so the default reads 100%', (tester) async {
      ChatCapabilities.current.value = ChatCapabilities.fromJson({
        'plan': 'premium',
        'features': {'custom_font': true},
      });
      addTearDown(
        () => ChatCapabilities.current.value = ChatCapabilities.legacy,
      );
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => MaterialApp(
            home: Scaffold(
              body: ChatAppearanceSheet(
                theme: ChatTheme.houExpress(),
                config: _config(_MemStore()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 1.0, reason: 'the default scale is 100%');
      // Every 5% from 85 to 135 is reachable, 100 included.
      expect(slider.divisions, 10);
      expect(slider.min, ChatAppearance.fontScaleMin);
      expect(slider.max, ChatAppearance.fontScaleMax);
    });
  });
}
