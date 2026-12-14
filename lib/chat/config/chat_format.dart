/// How the package turns the host's raw values into text. One place, so no
/// widget ever spells a format literal of its own.
///
/// A context card line says what KIND a value is (`money`, `date`,
/// `datetime`); the widget asks this for the text. A host whose numbers or
/// dates must read its own way passes its own functions in - that is the only
/// override point, and it keeps meaning host-side where it belongs.
library;

/// The money/date formatting path. Pass one to `VSChatOptions.format`.
///
/// The defaults are deliberately plain and Khmer-safe: grouped digits, and a
/// numeric `YYYY-MM-DD` date. Neither reads a month-name or weekday table, so
/// neither changes shape with the language.
class ChatFormat {
  const ChatFormat({
    this.decimals = 2,
    this.symbols = const {},
    this.money,
    this.date,
    this.dateTime,
  });

  /// How many decimals a formatted amount shows. Overridden for the
  /// currencies that are conventionally written whole ([zeroDecimal]).
  final int decimals;

  /// Extra or replacement currency-code -> symbol entries, laid over
  /// [currencySymbols]. A code with no symbol anywhere prints as the code.
  final Map<String, String> symbols;

  /// The host's own money formatter, given the raw value exactly as the card
  /// carried it and the card's currency code, if any. The package reaches for
  /// no formatter of the host's: this is the only way one gets in.
  final String Function(String raw, String? currency)? money;

  /// The host's own date formatter, given the parsed instant in local time.
  /// Only called for a value that parsed; an unparseable one is shown as-is.
  final String Function(DateTime at)? date;

  /// The host's own date-and-time formatter. Falls back to [date] when unset,
  /// then to the package default.
  final String Function(DateTime at)? dateTime;

  /// A `kind: "money"` value as text.
  ///
  /// [raw] is normally a bare number, as the contract requires. A host that
  /// sends an already-formatted string gets it back UNCHANGED rather than
  /// zeroed - that is the whole point of money having its own path.
  String formatMoney(String raw, {String? currency}) =>
      money?.call(raw, currency) ??
      defaultMoney(
        raw,
        currency: currency,
        decimals: decimalsFor(currency),
        symbols: symbols,
      );

  /// A `kind: "date"` value as text.
  String formatDate(String raw) {
    final at = _parse(raw);
    if (at == null) return raw; // not a date we know - the host's words stand
    return date?.call(at) ?? defaultDate(at);
  }

  /// A `kind: "datetime"` value as text.
  String formatDateTime(String raw) {
    final at = _parse(raw);
    if (at == null) return raw;
    return dateTime?.call(at) ?? date?.call(at) ?? defaultDateTime(at);
  }

  static DateTime? _parse(String raw) =>
      DateTime.tryParse(raw.trim())?.toLocal();

  /// How many decimals [currency] is written with: none for the currencies
  /// conventionally written whole, else [decimals].
  int decimalsFor(String? currency) =>
      currency != null && zeroDecimal.contains(currency.trim().toUpperCase())
      ? 0
      : decimals;

  /// Currencies conventionally written without a fractional part. A riel
  /// amount shown as `12,000.00` reads wrong to everyone who uses it.
  static const Set<String> zeroDecimal = {
    'KHR',
    'VND',
    'JPY',
    'KRW',
    'IDR',
    'LAK',
    'MMK',
  };

  /// Currency code -> symbol. A code that is not here prints as the code
  /// itself ("CHF 1,200.00"), which is wrong for nobody.
  static const Map<String, String> currencySymbols = {
    'USD': r'$',
    'KHR': '៛',
    'EUR': '€',
    'GBP': '£',
    'JPY': '¥',
    'CNY': '¥',
    'THB': '฿',
    'VND': '₫',
    'PHP': '₱',
    'INR': '₹',
    'KRW': '₩',
  };

  /// Symbols that are written AFTER the amount.
  static const Set<String> trailingSymbols = {'៛', '₫'};

  /// `2026-12-01`. Digits and dashes only, so it reads the same in every
  /// language the host ships.
  static String defaultDate(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)}';
  }

  /// `2026-12-01 10:00`, on the same digits-only principle.
  static String defaultDateTime(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${defaultDate(at)} ${two(at.hour)}:${two(at.minute)}';
  }

  /// A grouped amount, with a symbol only when a currency says which.
  ///
  /// Per the contract a money value is a RAW NUMBER. Three cases:
  /// - a bare number (`12.5`, `"1234.5"`) is grouped and given its decimals;
  /// - an already-formatted string (`"$12.50"`, `"1,234.50"`) is returned
  ///   UNCHANGED - never re-parsed into `0.00`;
  /// - anything no number can be read from is returned unchanged too.
  ///
  /// With no [currency] the number is printed bare, as the contract says: the
  /// widget does not get to guess whose money this is.
  static String defaultMoney(
    String raw, {
    String? currency,
    int decimals = 2,
    Map<String, String> symbols = const {},
  }) {
    final value = raw.trim();
    if (value.isEmpty) return value;
    // Decoration means the host already formatted it; leave its words alone.
    if (looksFormatted(value)) return raw;
    final amount = parseAmount(value);
    if (amount == null) return raw;

    final digits = group(amount.abs().toStringAsFixed(decimals));
    final symbol = symbolFor(currency, symbols);
    final body = symbol.isEmpty
        ? digits
        : trailingSymbols.contains(symbol)
        ? '$digits$symbol'
        : '$symbol$digits';
    return amount < 0 ? '-$body' : body;
  }

  /// Has [raw] been formatted already? Anything beyond digits, a decimal
  /// point, a sign and spaces - a grouping comma, a currency symbol, a code -
  /// means the host wrote it out itself.
  static bool looksFormatted(String raw) =>
      RegExp(r'[^0-9.\-+\s]').hasMatch(raw.trim());

  /// The symbol for [currency]: the host's own table first, then the built-in
  /// one, then the code itself with a space. Empty when there is no currency.
  static String symbolFor(String? currency, [Map<String, String> own = const {}]) {
    final code = currency?.trim().toUpperCase();
    if (code == null || code.isEmpty) return '';
    final symbol = own[code] ?? currencySymbols[code];
    return symbol ?? '$code ';
  }

  /// Digits of [fixed] (already `toStringAsFixed`) grouped in threes.
  static String group(String fixed) {
    final dot = fixed.indexOf('.');
    final whole = dot < 0 ? fixed : fixed.substring(0, dot);
    final rest = dot < 0 ? '' : fixed.substring(dot);
    final out = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
      out.write(whole[i]);
    }
    return '$out$rest';
  }

  /// The number inside [raw], or null when there is none. Kept tolerant on
  /// purpose: it is the last line of defence for a host that sends a grouped
  /// string anyway, and it must never answer 0 for a value it cannot read.
  /// With both `,` and `.` present the LAST is the decimal mark; with only one,
  /// it is a decimal mark when it appears once with one or two digits after it
  /// (so `1,234` is one thousand two hundred, not 1.234).
  static num? parseAmount(String raw) {
    var s = raw.replaceAll(RegExp(r'[^0-9.,\-]'), '');
    if (s.isEmpty) return null;
    final negative = s.startsWith('-');
    s = s.replaceAll('-', '');
    if (s.isEmpty) return null;

    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');
    String? decimalMark;
    if (lastDot >= 0 && lastComma >= 0) {
      decimalMark = lastDot > lastComma ? '.' : ',';
    } else if (lastDot >= 0 || lastComma >= 0) {
      final mark = lastDot >= 0 ? '.' : ',';
      final at = lastDot >= 0 ? lastDot : lastComma;
      final after = s.length - at - 1;
      final once = mark.allMatches(s).length == 1;
      if (once && after >= 1 && after <= 2) decimalMark = mark;
    }

    final whole = decimalMark == null
        ? s.replaceAll(RegExp(r'[.,]'), '')
        : s
              .substring(0, s.lastIndexOf(decimalMark))
              .replaceAll(RegExp(r'[.,]'), '');
    final frac = decimalMark == null
        ? ''
        : s.substring(s.lastIndexOf(decimalMark) + 1);
    final parsed = num.tryParse(frac.isEmpty ? whole : '$whole.$frac');
    if (parsed == null) return null;
    return negative ? -parsed : parsed;
  }
}
