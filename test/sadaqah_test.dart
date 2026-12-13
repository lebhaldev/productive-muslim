import 'package:flutter_test/flutter_test.dart';
import 'package:nurday/core/sadaqah.dart';

void main() {
  const family = SadaqahRecipient(id: 'r1', name: 'Aunt', group: 'Family');
  const cousin = SadaqahRecipient(id: 'r2', name: 'Cousin', group: 'Family');
  const mosque = SadaqahRecipient(id: 'r3', name: 'Local mosque');
  SadaqahGift g(
    String id,
    String to,
    double a,
    String day, [
    String c = 'MAD',
  ]) => SadaqahGift(id: id, recipientId: to, amount: a, currency: c, day: day);

  final book = const SadaqahBook(recipients: [family, cousin, mosque])
      .withGift(g('g1', 'r1', 100, '2026-10-01'))
      .withGift(g('g2', 'r2', 50, '2026-10-20'))
      .withGift(g('g3', 'r3', 30, '2026-11-02'))
      .withGift(g('g4', 'r3', 20, '2026-12-07'))
      .withGift(g('g5', 'r1', 10, '2026-12-08', 'EUR'));
  final today = DateTime(2026, 12, 13, 12);

  test('round trips through the setting, keeping notes and groups', () {
    final withNote = book.withGift(
      const SadaqahGift(
        id: 'g6',
        recipientId: 'r3',
        amount: 5.5,
        currency: 'MAD',
        day: '2026-12-01',
        note: 'Friday',
      ),
    );
    final back = decodeSadaqah(encodeSadaqah(withNote));
    expect(back.recipients.map((r) => r.group), ['Family', 'Family', null]);
    expect(back.gifts.length, 6);
    expect(back.gifts.last.note, 'Friday');
    expect(back.gifts.last.amount, 5.5);
  });

  test('bad data is skipped, not fatal', () {
    expect(decodeSadaqah('not json').isEmpty, isTrue);
    final b = decodeSadaqah(
      '{"recipients":[{"id":"r1","name":"A"}],"gifts":['
      '{"id":"a","to":"r1","amount":5,"currency":"MAD","day":"2026-02-30"},'
      '{"id":"b","to":"nobody","amount":5,"currency":"MAD","day":"2026-02-01"},'
      '{"id":"c","to":"r1","amount":5,"currency":"MAD","day":"2026-02-01"}]}',
    );
    expect(b.gifts.map((g) => g.id), ['c']);
  });

  test('monthly totals keep currencies apart and include empty months', () {
    final t = totalsByPeriod(book, SadaqahPeriod.month, 'MAD', today, count: 4);
    expect(t.map((x) => x.start.month), [9, 10, 11, 12]);
    expect(t.map((x) => x.total), [0, 150, 30, 20]);
    expect(
      totalsByPeriod(book, SadaqahPeriod.month, 'EUR', today).last.total,
      10,
    );
    expect(book.currencies, ['EUR', 'MAD']);
  });

  test('weeks start on the given day', () {
    // 13 December 2026 is a Sunday.
    expect(periodStart(today, SadaqahPeriod.week).day, 7);
    expect(
      periodStart(today, SadaqahPeriod.week, firstWeekday: DateTime.sunday).day,
      13,
    );
    expect(
      periodStart(
        today,
        SadaqahPeriod.week,
        firstWeekday: DateTime.saturday,
      ).day,
      12,
    );
    final w = totalsByPeriod(book, SadaqahPeriod.week, 'MAD', today, count: 2);
    expect(w.last.total, 20);
  });

  test('yearly totals and breakdown by recipient and by group', () {
    final y = totalsByPeriod(book, SadaqahPeriod.year, 'MAD', today, count: 1);
    expect(y.single.total, 200);
    final start = DateTime(2026, 1, 1, 12);
    final people = breakdown(book, SadaqahPeriod.year, 'MAD', start);
    expect(people.map((s) => (s.label, s.total)), [
      ('Aunt', 100.0),
      ('Cousin', 50.0),
      ('Local mosque', 50.0),
    ]);
    final groups = breakdown(
      book,
      SadaqahPeriod.year,
      'MAD',
      start,
      byGroup: true,
    );
    expect(groups.map((s) => (s.label, s.total)), [
      ('Family', 150.0),
      ('No group', 50.0),
    ]);
  });

  test('removing a recipient removes their gifts', () {
    final b = book.withoutRecipient('r1');
    expect(b.gifts.any((g) => g.recipientId == 'r1'), isFalse);
    expect(b.recipients.length, 2);
  });
}
