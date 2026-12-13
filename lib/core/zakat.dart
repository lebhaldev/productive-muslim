import 'dart:convert';

/// The standard figures the calculator uses. Guidance only; the screen says
/// to ask a scholar about your own situation.
const goldNisabGrams = 85.0;
const silverNisabGrams = 595.0;
const zakatRate = 0.025;

enum NisabBasis {
  gold(goldNisabGrams),
  silver(silverNisabGrams);

  const NisabBasis(this.grams);
  final double grams;

  static NisabBasis parse(String? s) =>
      values.firstWhere((b) => b.name == s, orElse: () => gold);
}

/// What the user entered, in their own currency (metals in grams).
class ZakatInput {
  const ZakatInput({
    this.cash = 0,
    this.goldGrams = 0,
    this.silverGrams = 0,
    this.goldPrice = 0,
    this.silverPrice = 0,
    this.business = 0,
    this.receivables = 0,
    this.debts = 0,
    this.basis = NisabBasis.gold,
    this.yearPassed = false,
  });

  final double cash;
  final double goldGrams;
  final double silverGrams;

  /// Price of one gram, entered by the user (no price feed).
  final double goldPrice;
  final double silverPrice;

  /// Goods held for sale.
  final double business;

  /// Money owed to the user that they expect to receive.
  final double receivables;

  /// Debts and bills due now; taken away from the total.
  final double debts;
  final NisabBasis basis;

  /// The user confirmed a lunar year has passed.
  final bool yearPassed;

  static const fields = [
    'cash',
    'goldGrams',
    'silverGrams',
    'goldPrice',
    'silverPrice',
    'business',
    'receivables',
    'debts',
  ];

  double operator [](String field) => switch (field) {
    'cash' => cash,
    'goldGrams' => goldGrams,
    'silverGrams' => silverGrams,
    'goldPrice' => goldPrice,
    'silverPrice' => silverPrice,
    'business' => business,
    'receivables' => receivables,
    'debts' => debts,
    _ => throw ArgumentError.value(field),
  };

  factory ZakatInput.fromValues(
    Map<String, double> v, {
    NisabBasis basis = NisabBasis.gold,
    bool yearPassed = false,
  }) {
    double f(String k) => (v[k] ?? 0).clamp(0, double.maxFinite).toDouble();
    return ZakatInput(
      cash: f('cash'),
      goldGrams: f('goldGrams'),
      silverGrams: f('silverGrams'),
      goldPrice: f('goldPrice'),
      silverPrice: f('silverPrice'),
      business: f('business'),
      receivables: f('receivables'),
      debts: f('debts'),
      basis: basis,
      yearPassed: yearPassed,
    );
  }
}

class ZakatResult {
  const ZakatResult({
    required this.goldValue,
    required this.silverValue,
    required this.assets,
    required this.net,
    required this.nisab,
    required this.meetsNisab,
    required this.due,
  });

  final double goldValue;
  final double silverValue;

  /// Everything that counts, before debts.
  final double assets;

  /// Assets less debts, never below zero.
  final double net;

  /// Nisab in money; null until the price for the chosen basis is entered.
  final double? nisab;
  final bool meetsNisab;

  /// 2.5% of [net] when it meets nisab and a lunar year has passed, else 0.
  final double due;

  /// At or above nisab, but the year is not confirmed yet: what it would be.
  double get wouldBe => meetsNisab ? net * zakatRate : 0;
}

ZakatResult calculateZakat(ZakatInput i) {
  final gold = i.goldGrams * i.goldPrice;
  final silver = i.silverGrams * i.silverPrice;
  final assets = i.cash + gold + silver + i.business + i.receivables;
  final net = (assets - i.debts).clamp(0, double.maxFinite).toDouble();
  final price = i.basis == NisabBasis.gold ? i.goldPrice : i.silverPrice;
  final nisab = price > 0 ? price * i.basis.grams : null;
  final meets = nisab != null && net > 0 && net >= nisab;
  return ZakatResult(
    goldValue: gold,
    silverValue: silver,
    assets: assets,
    net: net,
    nisab: nisab,
    meetsNisab: meets,
    due: meets && i.yearPassed ? net * zakatRate : 0,
  );
}

/// Reads a typed amount: spaces and grouping marks are ignored, and the
/// decimal mark may be a dot or a comma. With one kind of mark, it is the
/// decimal mark when it matches [decimalSep] or is not followed by exactly
/// three digits. Eastern Arabic digits are read too. Null when empty or not
/// a number.
double? parseAmount(String text, {String decimalSep = '.'}) {
  final b = StringBuffer();
  for (final c in text.runes) {
    // Arabic-Indic (U+0660…) and extended Arabic-Indic (U+06F0…) digits.
    if (c >= 0x0660 && c <= 0x0669) {
      b.writeCharCode(0x30 + c - 0x0660);
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      b.writeCharCode(0x30 + c - 0x06F0);
    } else if (c == 0x066B) {
      b.write('.'); // Arabic decimal separator
    } else if (c == 0x066C) {
      b.write(','); // Arabic thousands separator
    } else if (c == 0x20 || c == 0xA0 || c == 0x202F || c == 0x27) {
      continue; // spaces and apostrophes used for grouping
    } else {
      b.writeCharCode(c);
    }
  }
  var s = b.toString();
  if (s.isEmpty) return null;
  final lastDot = s.lastIndexOf('.');
  final lastComma = s.lastIndexOf(',');
  String dec;
  if (lastDot >= 0 && lastComma >= 0) {
    dec = lastDot > lastComma ? '.' : ',';
  } else if (lastDot >= 0 || lastComma >= 0) {
    final mark = lastDot >= 0 ? '.' : ',';
    final count = mark.allMatches(s).length;
    final after = s.length - s.lastIndexOf(mark) - 1;
    if (count > 1) {
      dec = mark == '.' ? ',' : '.'; // repeated: it groups thousands
    } else if (mark == decimalSep || after != 3) {
      dec = mark;
    } else {
      dec = mark == '.' ? ',' : '.';
    }
  } else {
    dec = '.';
  }
  final group = dec == '.' ? ',' : '.';
  s = s.replaceAll(group, '').replaceAll(dec, '.');
  if (!RegExp(r'^\d*\.?\d*$').hasMatch(s) || s == '.') return null;
  return double.tryParse(s);
}

/// Saved under the `zakat` setting: the typed text of each field, the
/// basis and the year switch.
String encodeZakat(
  Map<String, String> texts,
  NisabBasis basis,
  bool yearPassed,
) => jsonEncode({
  for (final e in texts.entries)
    if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
  'basis': basis.name,
  'yearPassed': yearPassed,
});

({Map<String, String> texts, NisabBasis basis, bool yearPassed}) decodeZakat(
  String? raw,
) {
  try {
    final m = jsonDecode(raw ?? '') as Map<String, dynamic>;
    return (
      texts: {
        for (final f in ZakatInput.fields)
          if (m[f] is String) f: m[f] as String,
      },
      basis: NisabBasis.parse(m['basis'] as String?),
      yearPassed: m['yearPassed'] == true,
    );
  } catch (_) {
    return (texts: const {}, basis: NisabBasis.gold, yearPassed: false);
  }
}
