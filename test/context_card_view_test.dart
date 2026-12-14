import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/chat/config/chat_format.dart';
import 'package:vs_chat_flutter/chat/context_card.dart';
import 'package:vs_chat_flutter/chat/widgets/chat_context_card_view.dart';

Widget _host(
  ChatContextCard card, {
  ChatFormat format = const ChatFormat(),
  Future<void> Function(String)? onDeeplink,
  Widget? Function(String, double)? iconBuilder,
}) => MaterialApp(
  home: Scaffold(
    body: ChatContextCardView(
      card: card,
      format: format,
      accent: const Color(0xFF475569),
      onDeeplink: onDeeplink,
      iconBuilder: iconBuilder,
    ),
  ),
);

ChatContextCard _parse(Map<String, dynamic> raw) =>
    ChatContextCard.tryParse(raw)!;

void main() {
  testWidgets('a snapshot card shows the host words, formatted', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': '6B01259649',
          'subtitle': 'Sokha · 012 345 678',
          'status': {'label': 'In transit', 'tone': 'info'},
          'lines': [
            {'label': 'COD', 'value': 12.5, 'kind': 'money', 'currency': 'USD'},
            {'label': 'Booked', 'value': '2026-12-01', 'kind': 'date'},
            {'label': 'Note', 'value': 'Leave at gate'},
          ],
        }),
      ),
    );

    expect(find.text('6B01259649'), findsOneWidget);
    expect(find.text('Sokha · 012 345 678'), findsOneWidget);
    expect(find.text('In transit'), findsOneWidget);
    // Through the formatter, not as the host's raw 12.5.
    expect(find.text(r'$12.50'), findsOneWidget);
    expect(find.text('2026-12-01'), findsOneWidget);
    expect(find.text('Leave at gate'), findsOneWidget);
  });

  testWidgets('a money line with no currency prints bare', (tester) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': 'T',
          'lines': [
            {'label': 'COD', 'value': 1234.5, 'kind': 'money'},
          ],
        }),
      ),
    );
    expect(find.text('1,234.50'), findsOneWidget);
  });

  testWidgets('a datetime line keeps its time', (tester) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': 'T',
          'lines': [
            {
              'label': 'Scanned',
              'value': '2026-12-13T10:00:00Z',
              'kind': 'datetime',
            },
          ],
        }),
      ),
    );
    final at = DateTime.parse('2026-12-13T10:00:00Z').toLocal();
    expect(find.text(ChatFormat.defaultDateTime(at)), findsOneWidget);
  });

  testWidgets('an unreadable money value is shown, not zeroed', (tester) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': 'T',
          'lines': [
            {'label': 'COD', 'value': 'to be confirmed', 'kind': 'money'},
          ],
        }),
      ),
    );

    expect(find.text('to be confirmed'), findsOneWidget);
    expect(find.text(r'$0.00'), findsNothing);
  });

  testWidgets('the host own formatter is what reaches the screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': 'T',
          'lines': [
            {'label': 'Payout', 'value': 12000, 'kind': 'money'},
          ],
        }),
        format: ChatFormat(money: (raw, currency) => 'KHR $raw'),
      ),
    );

    expect(find.text('KHR 12000'), findsOneWidget);
  });

  testWidgets('a stale full snapshot in minimal mode is scrubbed at render', (
    tester,
  ) async {
    // The parse already drops the extras; this proves the render gate holds
    // even when a card object somehow carries them with mode == minimal.
    await tester.pumpWidget(
      _host(
        const ChatContextCard(
          title: 'MRN-0042',
          subtitle: 'Sokha · 012 345 678',
          status: ChatContextCardStatus(label: 'Admitted'),
          lines: [ChatContextCardLine(label: 'Diagnosis', value: 'X')],
          updatedAt: null,
          deeplink: 'hms://patient/42',
          mode: ChatCardMode.minimal,
        ),
        onDeeplink: (_) async {},
      ),
    );

    expect(find.text('MRN-0042'), findsOneWidget);
    expect(find.text('Sokha · 012 345 678'), findsNothing);
    expect(find.text('Admitted'), findsNothing);
    expect(find.text('Diagnosis'), findsNothing);
    expect(find.text('X'), findsNothing);
    expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
  });

  testWidgets('a minimal card shows the title and nothing else', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'mode': 'minimal',
          'title': 'MRN-0042',
          'subtitle': 'Sokha',
          'status': {'label': 'Admitted', 'tone': 'info'},
          'lines': [
            {'label': 'Diagnosis', 'value': 'X'},
          ],
          'deeplink': 'hms://patient/42',
        }),
        onDeeplink: (_) async {},
      ),
    );

    expect(find.text('MRN-0042'), findsOneWidget);
    expect(find.text('Sokha'), findsNothing);
    expect(find.text('Admitted'), findsNothing);
    expect(find.text('Diagnosis'), findsNothing);
    expect(find.text('X'), findsNothing);
    // The deeplink survives: it is how the live record is reached.
    expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
  });

  testWidgets('no deeplink handler means no control to press', (tester) async {
    await tester.pumpWidget(
      _host(_parse({'title': 'T', 'deeplink': 'dms://package/1'})),
    );
    expect(find.byIcon(Icons.open_in_new_rounded), findsNothing);
  });

  testWidgets('the deeplink goes to the host, verbatim', (tester) async {
    String? opened;
    await tester.pumpWidget(
      _host(
        _parse({'title': 'T', 'deeplink': 'dms://package/718421'}),
        onDeeplink: (link) async => opened = link,
      ),
    );

    await tester.tap(find.byIcon(Icons.open_in_new_rounded));
    await tester.pumpAndSettle();
    expect(opened, 'dms://package/718421');
  });

  testWidgets('the lines fold away and come back', (tester) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': 'T',
          'lines': [
            {'label': 'COD', 'value': 12.5, 'kind': 'money', 'currency': 'USD'},
          ],
        }),
      ),
    );

    expect(find.text(r'$12.50'), findsOneWidget);
    await tester.tap(find.text('T'));
    await tester.pumpAndSettle();
    expect(find.text(r'$12.50'), findsNothing);
    await tester.tap(find.text('T'));
    await tester.pumpAndSettle();
    expect(find.text(r'$12.50'), findsOneWidget);
  });

  testWidgets('an unresolved icon token simply draws no icon', (tester) async {
    await tester.pumpWidget(
      _host(
        _parse({'title': 'T', 'icon': 'package'}),
        iconBuilder: (token, size) => null,
      ),
    );
    expect(find.text('T'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the host icon is drawn when it resolves", (tester) async {
    await tester.pumpWidget(
      _host(
        _parse({'title': 'T', 'icon': 'package'}),
        iconBuilder: (token, size) =>
            Icon(Icons.inventory_2_outlined, size: size),
      ),
    );
    expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
  });

  testWidgets('a long Khmer label wraps instead of overflowing', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _parse({
          'title': 'លេខកញ្ចប់ 6B01259649',
          'subtitle': 'សុខា · 012 345 678',
          'lines': [
            {
              'label': 'ប្រាក់ត្រូវទារពីអ្នកទទួលនៅពេលដឹកជញ្ជូនដល់ទីកន្លែង',
              'value': 12.5,
              'kind': 'money',
              'currency': 'USD',
            },
          ],
        }),
      ),
    );

    // No overflow is reported, and the formatted value still reads.
    expect(tester.takeException(), isNull);
    expect(find.text(r'$12.50'), findsOneWidget);
  });
}
