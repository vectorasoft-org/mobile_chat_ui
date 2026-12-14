import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/chat/config/chat_format.dart';
import 'package:vs_chat_flutter/chat/context_card.dart';

void main() {
  group('ChatContextCard.tryParse', () {
    test('reads the whole contract', () {
      final card = ChatContextCard.tryParse({
        'title': '6B01259649',
        'subtitle': 'Sokha · 012 345 678',
        'mode': 'snapshot',
        'status': {'label': 'In transit', 'tone': 'info'},
        'lines': [
          // A money value is a RAW NUMBER, per the contract.
          {'label': 'COD', 'value': 12.50, 'kind': 'money', 'currency': 'USD'},
          {'label': 'Booked', 'value': '2026-12-01', 'kind': 'date'},
          {'label': 'Scanned', 'value': '2026-12-13T10:00:00Z', 'kind': 'datetime'},
          {'label': 'Note', 'value': 'Leave at gate'},
        ],
        'deeplink': 'dms://package/718421',
        'icon': 'package',
        'updated_at': '2026-12-13T10:00:00Z',
      })!;

      expect(card.title, '6B01259649');
      expect(card.subtitle, 'Sokha · 012 345 678');
      expect(card.status!.label, 'In transit');
      expect(card.status!.tone, ChatCardTone.info);
      expect(card.lines.map((l) => l.label), [
        'COD',
        'Booked',
        'Scanned',
        'Note',
      ]);
      expect(card.lines[0].kind, ChatCardLineKind.money);
      expect(card.lines[0].currency, 'USD');
      expect(card.lines[1].kind, ChatCardLineKind.date);
      expect(card.lines[2].kind, ChatCardLineKind.datetime);
      expect(card.lines[3].kind, ChatCardLineKind.text);
      expect(card.deeplink, 'dms://package/718421');
      expect(card.icon, 'package');
      expect(card.updatedAt, DateTime.parse('2026-12-13T10:00:00Z'));
      expect(card.mode, ChatCardMode.snapshot);
    });

    test('a card-level currency backs a line that names none', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'currency': 'KHR',
        'lines': [
          {'label': 'COD', 'value': 12000, 'kind': 'money'},
          {'label': 'Fee', 'value': 2, 'kind': 'money', 'currency': 'USD'},
        ],
      })!;

      expect(card.currency, 'KHR');
      expect(card.currencyFor(card.lines[0]), 'KHR');
      // The line's own currency wins over the card's.
      expect(card.currencyFor(card.lines[1]), 'USD');
    });

    test('an absent or shapeless card is no card', () {
      expect(ChatContextCard.tryParse(null), isNull);
      expect(ChatContextCard.tryParse('package'), isNull);
      expect(ChatContextCard.tryParse(const []), isNull);
    });

    test('title is the one required field', () {
      expect(ChatContextCard.tryParse({'subtitle': 'orphan'}), isNull);
      expect(ChatContextCard.tryParse({'title': '   '}), isNull);
    });

    test('an unknown tone still draws, as neutral', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'status': {'label': 'Escalated', 'tone': 'magenta'},
      })!;
      expect(card.status!.label, 'Escalated');
      expect(card.status!.tone, ChatCardTone.neutral);
    });

    test('a status with no label is nothing to draw', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'status': {'tone': 'danger'},
      })!;
      expect(card.status, isNull);
    });

    test('an unknown kind keeps the value, unformatted', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'lines': [
          {'label': 'Weight', 'value': '2.4kg', 'kind': 'mass'},
        ],
      })!;
      expect(card.lines.single.value, '2.4kg');
      expect(card.lines.single.kind, ChatCardLineKind.text);
    });

    test('valueless lines and junk entries are dropped, order is kept', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'lines': [
          {'label': 'A', 'value': '1'},
          {'label': 'B', 'value': ''},
          'not a line',
          {'label': 'C', 'value': '3'},
        ],
      })!;
      expect(card.lines.map((l) => l.label), ['A', 'C']);
    });

    test('fields this build does not know are ignored', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'priority': 'high',
        'tags': ['vip'],
        'lines': [
          {'label': 'A', 'value': '1', 'kind': 'text', 'emphasis': true},
        ],
      })!;
      expect(card.title, 'T');
      expect(card.lines.single.value, '1');
    });

    test('a malformed lines value is simply no lines', () {
      final card = ChatContextCard.tryParse({'title': 'T', 'lines': 'none'})!;
      expect(card.lines, isEmpty);
    });

    test('an unparseable updated_at is just absent', () {
      final card = ChatContextCard.tryParse({
        'title': 'T',
        'updated_at': 'last tuesday',
      })!;
      expect(card.updatedAt, isNull);
    });

    group('mode', () {
      test('absent means snapshot', () {
        expect(
          ChatContextCard.tryParse({'title': 'T'})!.mode,
          ChatCardMode.snapshot,
        );
      });

      test('the channel supplies the mode when the card names none', () {
        final card = ChatContextCard.tryParse({
          'title': 'MRN-0042',
          'subtitle': 'Sokha',
        }, channelMode: ChatCardMode.minimal)!;
        expect(card.mode, ChatCardMode.minimal);
        expect(card.subtitle, isNull);
      });

      test('the card own mode wins over the channel', () {
        final card = ChatContextCard.tryParse({
          'title': 'T',
          'mode': 'snapshot',
          'subtitle': 'kept',
        }, channelMode: ChatCardMode.minimal)!;
        expect(card.mode, ChatCardMode.snapshot);
        expect(card.subtitle, 'kept');
      });

      test('minimal keeps only the title and the deeplink', () {
        final card = ChatContextCard.tryParse({
          'mode': 'minimal',
          'title': 'MRN-0042',
          'subtitle': 'Sokha · 012 345 678',
          'status': {'label': 'Admitted', 'tone': 'info'},
          'lines': [
            {'label': 'COD', 'value': r'$12.50', 'kind': 'money'},
          ],
          'deeplink': 'hms://patient/42',
          'icon': 'patient',
          'updated_at': '2026-12-13T10:00:00Z',
        })!;

        expect(card.title, 'MRN-0042');
        expect(card.deeplink, 'hms://patient/42');
        expect(card.subtitle, isNull);
        expect(card.status, isNull);
        expect(card.lines, isEmpty);
        expect(card.icon, isNull);
        expect(card.updatedAt, isNull);
        expect(card.hasDetail, isFalse);
      });

      test('a mode this build cannot read withholds rather than shows', () {
        // mode is a sensitivity flag: a future mode almost certainly means
        // "show less", so an old build must not fall open to snapshot.
        final card = ChatContextCard.tryParse({
          'mode': 'redacted',
          'title': 'MRN-0042',
          'subtitle': 'Sokha',
          'lines': [
            {'label': 'Diagnosis', 'value': 'X'},
          ],
        })!;
        expect(card.mode, ChatCardMode.minimal);
        expect(card.subtitle, isNull);
        expect(card.lines, isEmpty);
      });
    });
  });

  group('ChatFormat.parseAmount', () {
    test('bare, grouped and already-formatted values agree', () {
      expect(ChatFormat.parseAmount('12.5'), 12.5);
      expect(ChatFormat.parseAmount(r'$12.50'), 12.5);
      expect(ChatFormat.parseAmount('1,234.50'), 1234.5);
      expect(ChatFormat.parseAmount(r'USD 1,234.50'), 1234.5);
      expect(ChatFormat.parseAmount('12 000៛'), 12000);
    });

    test('a lone grouping comma is not a decimal mark', () {
      expect(ChatFormat.parseAmount('1,234'), 1234);
      expect(ChatFormat.parseAmount('1,234,567'), 1234567);
    });

    test('the European convention reads too', () {
      expect(ChatFormat.parseAmount('1.234,50'), 1234.5);
      expect(ChatFormat.parseAmount('12,50'), 12.5);
    });

    test('negatives keep their sign', () {
      expect(ChatFormat.parseAmount(r'-$12.50'), -12.5);
    });

    test('a value with no number in it is no number', () {
      expect(ChatFormat.parseAmount('n/a'), isNull);
      expect(ChatFormat.parseAmount(''), isNull);
      expect(ChatFormat.parseAmount('—'), isNull);
    });
  });

  group('ChatFormat.formatMoney', () {
    const f = ChatFormat();

    test('a raw number with no currency prints bare', () {
      // The contract: with no currency the widget does not guess a symbol.
      expect(f.formatMoney('12.5'), '12.50');
      expect(f.formatMoney('1234567.5'), '1,234,567.50');
    });

    test('a currency code gives it a symbol', () {
      expect(f.formatMoney('12.5', currency: 'USD'), r'$12.50');
      expect(f.formatMoney('1234.5', currency: 'EUR'), '€1,234.50');
    });

    test('a riel amount trails its symbol and drops the decimals', () {
      expect(f.formatMoney('12000', currency: 'KHR'), '12,000៛');
    });

    test('a currency with no symbol prints as its code', () {
      expect(f.formatMoney('1200', currency: 'CHF'), 'CHF 1,200.00');
    });

    test('the NaN trap: an already-formatted string passes through', () {
      // Never re-parsed, never '0.00' - the whole reason money has its own
      // path. This is the >= 1,000 bug the contract calls out.
      expect(f.formatMoney(r'$12.50'), r'$12.50');
      expect(f.formatMoney('1,234.50'), '1,234.50');
      expect(f.formatMoney('1,234.50', currency: 'USD'), '1,234.50');
      expect(f.formatMoney('12,000៛'), '12,000៛');
    });

    test('a value no number can be read from is shown unchanged', () {
      expect(f.formatMoney('n/a'), 'n/a');
      expect(f.formatMoney('to be confirmed'), 'to be confirmed');
      expect(f.formatMoney(''), '');
    });

    test('a negative reads as one amount, not two symbols', () {
      expect(f.formatMoney('-12.5', currency: 'USD'), r'-$12.50');
    });

    test('the host can add or replace a symbol', () {
      const own = ChatFormat(symbols: {'CHF': 'Fr.'});
      expect(own.formatMoney('1200', currency: 'CHF'), 'Fr.1,200.00');
    });

    test('the host decides the decimals', () {
      const whole = ChatFormat(decimals: 0);
      expect(whole.formatMoney('12000', currency: 'USD'), r'$12,000');
    });

    test('a host formatter wins outright, and is told the currency', () {
      String? seen;
      final own = ChatFormat(
        money: (raw, currency) {
          seen = currency;
          return 'KHR $raw';
        },
      );
      expect(own.formatMoney('12.5', currency: 'USD'), 'KHR 12.5');
      expect(seen, 'USD');
    });
  });

  group('ChatFormat.formatDate', () {
    const f = ChatFormat();

    test('a plain date keeps its day', () {
      expect(f.formatDate('2026-12-01'), '2026-12-01');
    });

    test('a timestamp is shown as its local day', () {
      final at = DateTime.parse('2026-12-13T10:00:00Z').toLocal();
      expect(f.formatDate('2026-12-13T10:00:00Z'), ChatFormat.defaultDate(at));
    });

    test('a value that is not a date is shown unchanged', () {
      expect(f.formatDate('next week'), 'next week');
      expect(f.formatDate('Q1'), 'Q1');
    });

    test('a host formatter is only asked about real dates', () {
      final own = ChatFormat(date: (at) => '${at.day}/${at.month}');
      expect(own.formatDate('2026-12-01'), '1/12');
      expect(own.formatDate('next week'), 'next week');
    });
  });

  group('ChatFormat.formatDateTime', () {
    const f = ChatFormat();

    test('a timestamp keeps its time, in local terms', () {
      final at = DateTime.parse('2026-12-13T10:00:00Z').toLocal();
      expect(
        f.formatDateTime('2026-12-13T10:00:00Z'),
        ChatFormat.defaultDateTime(at),
      );
      expect(ChatFormat.defaultDateTime(at), contains(':'));
    });

    test('a value that is not a time is shown unchanged', () {
      expect(f.formatDateTime('whenever'), 'whenever');
    });

    test('it falls back to the host date formatter when it has no own', () {
      final own = ChatFormat(date: (at) => 'D${at.day}');
      expect(own.formatDateTime('2026-12-01T08:30:00Z'), startsWith('D'));
    });

    test('a host datetime formatter wins over its date one', () {
      final own = ChatFormat(
        date: (at) => 'DATE',
        dateTime: (at) => 'DATETIME',
      );
      expect(own.formatDateTime('2026-12-01T08:30:00Z'), 'DATETIME');
      expect(own.formatDate('2026-12-01'), 'DATE');
    });
  });
}
