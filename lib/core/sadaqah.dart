import 'dart:convert';

import 'day_key.dart';

/// Setting that holds the sadaqah log on this phone. It is a settings value,
/// so it goes into every backup with the rest of the settings.
const sadaqahSettingKey = 'sadaqah';

/// Someone the user gives to: a person, a family, a mosque, a charity.
/// [group] is an optional label to see several recipients together.
class SadaqahRecipient {
  const SadaqahRecipient({required this.id, required this.name, this.group});

  final String id;
  final String name;
  final String? group;

  SadaqahRecipient copyWith({String? name, String? group}) =>
      SadaqahRecipient(id: id, name: name ?? this.name, group: group);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (group != null) 'group': group,
  };
}

/// One gift: how much, in which currency, to whom, on which day.
class SadaqahGift {
  const SadaqahGift({
    required this.id,
    required this.recipientId,
    required this.amount,
    required this.currency,
    required this.day,
    this.note,
  });

  final String id;
  final String recipientId;
  final double amount;

  /// What the user typed, like MAD or EUR. Amounts are never converted.
  final String currency;

  /// Local day key, `YYYY-MM-DD`.
  final String day;
  final String? note;

  Map<String, Object?> toJson() => {
    'id': id,
    'to': recipientId,
    'amount': amount,
    'currency': currency,
    'day': day,
    if (note != null) 'note': note,
  };
}

/// Everything the user logged.
class SadaqahBook {
  const SadaqahBook({this.recipients = const [], this.gifts = const []});

  final List<SadaqahRecipient> recipients;
  final List<SadaqahGift> gifts;

  bool get isEmpty => recipients.isEmpty && gifts.isEmpty;

  SadaqahRecipient? recipient(String id) {
    for (final r in recipients) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Groups in the order they were first used.
  List<String> get groups => [
    for (final g in {
      for (final r in recipients)
        if (r.group != null) r.group!,
    })
      g,
  ];

  /// Currencies used, the most recent gift's first.
  List<String> get currencies {
    final sorted = [...gifts]..sort((a, b) => b.day.compareTo(a.day));
    return [
      for (final c in {for (final g in sorted) g.currency}) c,
    ];
  }

  /// Gifts newest first.
  List<SadaqahGift> get recent =>
      [...gifts]..sort((a, b) => b.day.compareTo(a.day));

  SadaqahBook withRecipient(SadaqahRecipient r) => SadaqahBook(
    recipients: [
      for (final x in recipients)
        if (x.id != r.id) x,
      r,
    ]..sort((a, b) => _order(a.id).compareTo(_order(b.id))),
    gifts: gifts,
  );

  SadaqahBook withGift(SadaqahGift g) => SadaqahBook(
    recipients: recipients,
    gifts: [
      for (final x in gifts)
        if (x.id != g.id) x,
      g,
    ],
  );

  SadaqahBook withoutGift(String id) => SadaqahBook(
    recipients: recipients,
    gifts: [
      for (final g in gifts)
        if (g.id != id) g,
    ],
  );

  /// Removes a recipient and every gift to them.
  SadaqahBook withoutRecipient(String id) => SadaqahBook(
    recipients: [
      for (final r in recipients)
        if (r.id != id) r,
    ],
    gifts: [
      for (final g in gifts)
        if (g.recipientId != id) g,
    ],
  );
}

int _order(String id) => int.tryParse(id.substring(1)) ?? 0;

/// A new id that sorts by creation time and is not in [taken].
String newSadaqahId(String prefix, DateTime now, Iterable<String> taken) {
  final used = taken.toSet();
  var n = now.microsecondsSinceEpoch;
  while (used.contains('$prefix$n')) {
    n++;
  }
  return '$prefix$n';
}

String encodeSadaqah(SadaqahBook b) => jsonEncode({
  'recipients': [for (final r in b.recipients) r.toJson()],
  'gifts': [for (final g in b.gifts) g.toJson()],
});

/// Both logs together, for restoring a backup with "Merge": every recipient
/// and gift from either side, matched by id, and [phone]'s copy wins when
/// both have the same one.
SadaqahBook mergeSadaqah(SadaqahBook phone, SadaqahBook other) {
  final recipientIds = {for (final r in phone.recipients) r.id};
  final giftIds = {for (final g in phone.gifts) g.id};
  return SadaqahBook(
    recipients: [
      ...phone.recipients,
      for (final r in other.recipients)
        if (recipientIds.add(r.id)) r,
    ]..sort((a, b) => _order(a.id).compareTo(_order(b.id))),
    gifts: [
      ...phone.gifts,
      for (final g in other.gifts)
        if (giftIds.add(g.id)) g,
    ],
  );
}

/// Reads what [encodeSadaqah] wrote. Anything unreadable is skipped rather
/// than losing the rest.
SadaqahBook decodeSadaqah(String? raw) {
  if (raw == null || raw.isEmpty) return const SadaqahBook();
  try {
    final m = jsonDecode(raw);
    if (m is! Map) return const SadaqahBook();
    final recipients = <SadaqahRecipient>[];
    for (final r in (m['recipients'] as List?) ?? const []) {
      if (r is Map && r['id'] is String && r['name'] is String) {
        final group = r['group'];
        recipients.add(
          SadaqahRecipient(
            id: r['id'] as String,
            name: r['name'] as String,
            group: group is String && group.isNotEmpty ? group : null,
          ),
        );
      }
    }
    final ids = {for (final r in recipients) r.id};
    final gifts = <SadaqahGift>[];
    for (final g in (m['gifts'] as List?) ?? const []) {
      if (g is! Map) continue;
      final amount = g['amount'];
      final day = g['day'];
      final to = g['to'];
      if (amount is! num || day is! String || to is! String) continue;
      if (!ids.contains(to) || !_validDay(day)) continue;
      final note = g['note'];
      gifts.add(
        SadaqahGift(
          id: g['id'] is String ? g['id'] as String : 'g${gifts.length}',
          recipientId: to,
          amount: amount.toDouble(),
          currency: g['currency'] is String ? g['currency'] as String : '',
          day: day,
          note: note is String && note.isNotEmpty ? note : null,
        ),
      );
    }
    return SadaqahBook(recipients: recipients, gifts: gifts);
  } catch (_) {
    return const SadaqahBook();
  }
}

bool _validDay(String day) {
  try {
    return dayKey(parseDayKey(day)) == day;
  } catch (_) {
    return false;
  }
}

/// How the totals are grouped.
enum SadaqahPeriod { week, month, year }

/// The first day of the period that holds [day]. Weeks start on
/// [firstWeekday] (DateTime.monday … DateTime.sunday).
DateTime periodStart(
  DateTime day,
  SadaqahPeriod p, {
  int firstWeekday = DateTime.monday,
}) => switch (p) {
  SadaqahPeriod.week => DateTime(
    day.year,
    day.month,
    day.day - (day.weekday - firstWeekday) % 7,
    12,
  ),
  SadaqahPeriod.month => DateTime(day.year, day.month, 1, 12),
  SadaqahPeriod.year => DateTime(day.year, 1, 1, 12),
};

/// The first day of the period [n] periods after the one starting at [start].
DateTime shiftPeriod(DateTime start, SadaqahPeriod p, int n) => switch (p) {
  SadaqahPeriod.week => DateTime(
    start.year,
    start.month,
    start.day + 7 * n,
    12,
  ),
  SadaqahPeriod.month => DateTime(start.year, start.month + n, 1, 12),
  SadaqahPeriod.year => DateTime(start.year + n, 1, 1, 12),
};

/// One period's total in one currency.
typedef SadaqahTotal = ({DateTime start, double total, int count});

/// Totals in [currency] for the [count] periods up to the one holding
/// [today], oldest first. Empty periods are included with 0.
List<SadaqahTotal> totalsByPeriod(
  SadaqahBook book,
  SadaqahPeriod p,
  String currency,
  DateTime today, {
  int count = 6,
  int firstWeekday = DateTime.monday,
}) {
  final last = periodStart(today, p, firstWeekday: firstWeekday);
  final starts = [
    for (var i = count - 1; i >= 0; i--) shiftPeriod(last, p, -i),
  ];
  return [
    for (final s in starts)
      () {
        final from = dayKey(s);
        final to = dayKey(shiftPeriod(s, p, 1));
        var total = 0.0;
        var n = 0;
        for (final g in book.gifts) {
          if (g.currency != currency) continue;
          if (g.day.compareTo(from) < 0 || g.day.compareTo(to) >= 0) continue;
          total += g.amount;
          n++;
        }
        return (start: s, total: total, count: n);
      }(),
  ];
}

/// One line of the breakdown: a recipient (or group) and their total.
typedef SadaqahShare = ({String label, String? id, double total, int count});

/// Who received what in [currency] during the period starting at [start],
/// largest first. With [byGroup], recipients without a group are listed
/// under [ungrouped].
List<SadaqahShare> breakdown(
  SadaqahBook book,
  SadaqahPeriod p,
  String currency,
  DateTime start, {
  bool byGroup = false,
  String ungrouped = 'No group',
}) {
  final from = dayKey(start);
  final to = dayKey(shiftPeriod(start, p, 1));
  final totals = <String, ({String label, String? id, double t, int n})>{};
  for (final g in book.gifts) {
    if (g.currency != currency) continue;
    if (g.day.compareTo(from) < 0 || g.day.compareTo(to) >= 0) continue;
    final r = book.recipient(g.recipientId);
    if (r == null) continue;
    final key = byGroup ? 'g:${r.group ?? ''}' : 'r:${r.id}';
    final label = byGroup ? (r.group ?? ungrouped) : r.name;
    final id = byGroup ? r.group : r.id;
    final prev = totals[key];
    totals[key] = (
      label: label,
      id: id,
      t: (prev?.t ?? 0) + g.amount,
      n: (prev?.n ?? 0) + 1,
    );
  }
  return [
    for (final v in totals.values)
      (label: v.label, id: v.id, total: v.t, count: v.n),
  ]..sort((a, b) => b.total.compareTo(a.total));
}
