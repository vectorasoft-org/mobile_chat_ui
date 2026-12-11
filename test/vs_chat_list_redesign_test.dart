// The conversation-list redesign (flat column + Channels dropdown + Unread
// toggle + last-activity sort + host-policy archive/resolve + staff Done).
// Drives the real
// VSChatWidget with a mocked host API (no socket: the token call returns a
// non-OK, so VSChatInbox.start() bails before opening one), and sets the
// inbox notifiers directly to exercise the live-driven paths.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/vschat/vs_chat.dart';
import 'package:vs_chat_flutter/vschat/vs_chat_inbox.dart';
import 'package:vs_chat_flutter/vschat/vs_chat_widget.dart';

const _day = 86400000;

String _iso(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms).toUtc().toIso8601String();

/// A Dio whose conversations call returns [convos] and whose token call fails
/// (so the inbox opens no socket during the widget test).
Dio _mockApi(List<Map<String, dynamic>> convos) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, h) {
        final Map<String, dynamic> body;
        if (o.path.contains('conversations')) {
          body = {'status': 'OK', 'data': convos};
        } else if (o.path.contains('resolve') || o.path.contains('mark-done')) {
          body = {
            'status': 'OK',
            'data': {'resolved': true},
          };
        } else {
          body = {'status': 'Error'}; // token etc: inbox opens no socket
        }
        h.resolve(Response(requestOptions: o, statusCode: 200, data: body));
      },
    ),
  );
  return dio;
}

void _init(List<Map<String, dynamic>> convos, {required bool canResolve}) {
  final dio = _mockApi(convos);
  VSChat.init(VSChatOptions(api: () async => dio, canResolve: canResolve));
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(home: VSChatWidget(showAppBar: false)),
  );
  await tester.pumpAndSettle();
}

/// The row titles currently on screen, top to bottom.
List<String> _rowTitles(WidgetTester tester) => tester
    .widgetList<VSChatAvatar>(find.byType(VSChatAvatar))
    .map((a) => a.label)
    .toList();

/// The Channels menu item values, in order (the menu must be open).
// The selectable channel values in the dropdown. The "Channels" section
// header is a disabled PopupMenuItem with no value, so skip the valueless ones.
List<String> _menuValues(WidgetTester tester) => tester
    .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
    .where((i) => i.value != null)
    .map((i) => i.value!)
    .toList();

/// Open the overflow ("More") dropdown that holds the channels past the
/// inline tabs.
Future<void> _openChannels(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('vschat-channels')));
  await tester.pumpAndSettle();
}

void main() {
  late int now;
  late List<Map<String, dynamic>> rooms;

  setUp(() {
    VSChatInbox.stop(); // reset the singleton inbox between tests
    now = DateTime.now().millisecondsSinceEpoch;
    rooms = [
      // Package, sort 3, 15d archive.
      {
        'channel_id': 'pkgA',
        'channel_type': 'business',
        'topic_name': 'Package',
        'topic_sort': 3,
        'auto_archive_days': 15,
        'last_opened_at': _iso(now - 2 * _day),
        'context': {'qr_code': 'PKG-A'},
      },
      {
        'channel_id': 'pkgB',
        'channel_type': 'business',
        'topic_name': 'Package',
        'topic_sort': 3,
        'auto_archive_days': 15,
        'last_opened_at': _iso(now - 40 * _day),
        'context': {'qr_code': 'PKG-B'},
      }, // archived
      {
        'channel_id': 'pkgC',
        'channel_type': 'business',
        'topic_name': 'Package',
        'topic_sort': 3,
        'auto_archive_days': 15,
        'last_opened_at': _iso(now - 40 * _day),
        'context': {'qr_code': 'PKG-C'},
      }, // old but unread -> kept
      // Order, sort 5.
      {
        'channel_id': 'ordA',
        'channel_type': 'business',
        'topic_name': 'Order',
        'topic_sort': 5,
        'auto_archive_days': 15,
        'last_opened_at': _iso(now - 1 * _day),
        'context': {'qr_code': 'ORD-A'},
      },
      // Customer Service desk, sort 8, never archives.
      {
        'channel_id': 'csA',
        'channel_type': 'direct',
        'topic_name': 'Customer Service',
        'topic_sort': 8,
        'name': 'Customer Service',
        'last_opened_at': _iso(now - 100 * _day),
      },
      {
        'channel_id': 'csR',
        'channel_type': 'direct',
        'topic_name': 'Customer Service',
        'topic_sort': 8,
        'name': 'Customer Service',
        'last_opened_at': _iso(now - 5 * _day),
        'resolved_at': _iso(now - 4 * _day),
      }, // resolved, no reopen -> hidden
      {
        'channel_id': 'csRe',
        'channel_type': 'direct',
        'topic_name': 'Customer Service',
        'topic_sort': 8,
        'name': 'Customer Service',
        'last_opened_at': _iso(now - 5 * _day),
        'resolved_at': _iso(now - 4 * _day),
      }, // reopened by a newer message -> shown
    ];
    // Live socket state: pkgC & ordA unread; csRe got a message after it was resolved.
    VSChatInbox.counts.value = {'pkgC': 2, 'ordA': 1};
    VSChatInbox.total.value = 3; // global unread -> the Unread toggle shows
    VSChatInbox.lastAt.value = {'csRe': now - 3600000}; // 1h ago, after resolved_at
  });

  tearDown(VSChatInbox.stop);

  testWidgets('archive + resolve filters hide the right rooms', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    final titles = _rowTitles(tester);
    expect(titles.contains('PKG-A'), isTrue, reason: '2d idle, kept');
    expect(titles.contains('PKG-B'), isFalse, reason: '40d idle, archived');
    expect(titles.contains('PKG-C'), isTrue, reason: 'old but unread, kept');
    expect(
      titles.contains('Customer Service'),
      isTrue,
      reason: 'csA never archives (+ csRe reopened)',
    );
    // csR resolved with no newer message is hidden; csA + csRe remain -> two CS rows.
    expect(titles.where((t) => t == 'Customer Service').length, 2);
  });

  testWidgets('rooms sort by last activity, newest first', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    final titles = _rowTitles(tester);
    // csRe (1h via inbox.lastAt) first; ordA (1d) before pkgA (2d); csA (100d) last.
    expect(titles.first, 'Customer Service'); // csRe
    expect(titles.indexOf('ORD-A') < titles.indexOf('PKG-A'), isTrue);
    expect(titles.last, 'Customer Service'); // csA, 100d idle
  });

  testWidgets('first channels are inline tabs, the rest go in the dropdown', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    // Three slots: All + the first channel inline, then the overflow dropdown.
    expect(find.byKey(const ValueKey('vschat-pill-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('vschat-pill-Package')), findsOneWidget);
    expect(find.byKey(const ValueKey('vschat-pill-Order')), findsNothing);
    await _openChannels(tester);
    // The dropdown holds the rest, still in sort order.
    expect(_menuValues(tester), ['Order', 'Customer Service']);
  });

  testWidgets('Unread toggle filters to unread rooms only', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('vschat-unread')));
    await tester.pumpAndSettle();
    final titles = _rowTitles(tester)..sort();
    expect(titles, ['ORD-A', 'PKG-C']);
  });

  testWidgets('picking an inline channel tab filters to it', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('vschat-pill-Package')));
    await tester.pumpAndSettle();
    final titles = _rowTitles(tester)..sort();
    expect(titles, ['PKG-A', 'PKG-C']); // pkgB archived
  });

  testWidgets('picking a channel from the dropdown filters to it', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    await _openChannels(tester);
    // Scope to the menu item: the rows also carry an "Order" topic tag.
    await tester.tap(find.descendant(
        of: find.byType(PopupMenuItem<String>), matching: find.text('Order')));
    await tester.pumpAndSettle();
    expect(_rowTitles(tester), ['ORD-A']);
  });

  testWidgets('defaultChannel opens the list scoped to that channel', (tester) async {
    final dio = _mockApi(rooms);
    VSChat.init(VSChatOptions(api: () async => dio, defaultChannel: 'Customer Service'));
    await _pump(tester);
    // Opens on Customer Service: only the two visible CS rows, no Package/Order.
    final titles = _rowTitles(tester);
    expect(titles.every((t) => t == 'Customer Service'), isTrue);
    expect(titles.length, 2);
  });

  testWidgets('no Done action when canResolve is false', (tester) async {
    _init(rooms, canResolve: false);
    await _pump(tester);
    expect(find.byIcon(Icons.check_circle_outline), findsNothing);
  });

  testWidgets('one Done action per visible row when canResolve is true', (
    tester,
  ) async {
    _init(rooms, canResolve: true);
    await _pump(tester);
    // Visible rows: pkgA, pkgC, ordA, csA, csRe = 5.
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(5));
  });

  testWidgets('tapping Done resolves and drops the row from the list', (
    tester,
  ) async {
    _init(rooms, canResolve: true);
    await _pump(tester);
    expect(_rowTitles(tester).contains('ORD-A'), isTrue);

    // ordA is the 2nd row (after csRe); tap its Done button.
    final doneButtons = find.byIcon(Icons.check_circle_outline);
    await tester.tap(doneButtons.at(1));
    await tester.pumpAndSettle();

    // Optimistically stamped resolved (last activity 1d ago < now) -> gone.
    expect(_rowTitles(tester).contains('ORD-A'), isFalse);
  });
}
