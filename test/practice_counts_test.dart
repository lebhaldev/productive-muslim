import 'package:flutter_test/flutter_test.dart';
import 'package:nurday/core/practice.dart';
import 'package:nurday/core/streak.dart';
import 'package:nurday/data/prayer/prayer.dart';
import 'package:nurday/data/reminders.dart';
import 'package:nurday/features/more/weekly_review.dart';

void main() {
  group('paused days leave the counts', () {
    const today = '2026-10-09';
    test('habit consistency reads 5 of 6 days with one day paused', () {
      final done = {
        '2026-10-09',
        '2026-10-08',
        '2026-10-07',
        '2026-10-05',
        '2026-10-04',
      };
      final c = consistency(done, today, {'2026-10-06'});
      expect(c, (done: 5, of: 6));
      expect(consistencyLabel(c), '5 of 6 days');
      expect(consistencyTag(c), '5 of the last 6 days');
      // A paused day with a tick is left out of both numbers too.
      expect(consistency(done, today, {'2026-10-07'}), (done: 4, of: 6));
    });

    test('prayer counts skip paused days, five a day otherwise', () {
      final logs = {
        '2026-10-09': {'fajr', 'dhuhr', 'asr'},
        '2026-10-08': {'fajr', 'dhuhr', 'asr', 'maghrib', 'isha'},
        '2026-10-07': {'fajr'},
      };
      final days = ['2026-10-07', '2026-10-08', '2026-10-09'];
      expect(prayerCounts(logs, days, {}), (done: 9, of: 15));
      expect(prayerCounts(logs, days, {'2026-10-07'}), (done: 8, of: 10));
      expect(prayerCounts(logs, days, days.toSet()), (done: 0, of: 0));
      // Only the five prayers count, never a stray name.
      expect(
        prayerCounts(
          {
            '2026-10-09': {'sunrise', 'fajr'},
          },
          ['2026-10-09'],
          {},
        ),
        (done: 1, of: 5),
      );
    });

    test('day counts leave paused days out', () {
      final c = dayCounts(
        ['a', 'b', 'c', 'd'],
        (d) => d == 'a' || d == 'c',
        {'c'},
      );
      expect(c, (done: 1, of: 3));
    });

    test('the weekly recap counts prayers of the days that count', () {
      final c = weekCounts(
        today: today,
        completions: {
          1: {'2026-10-09', '2026-10-06'},
        },
        excused: {'2026-10-06', '2026-10-05'},
        prayers: {
          '2026-10-09': {'fajr', 'dhuhr'},
          '2026-10-06': {'fajr'},
        },
        moods: const {},
        journalDays: const {},
      );
      expect(c.habitDays, 1);
      expect(c.habitOf, 5);
      expect(c.prayers, 2);
      expect(c.prayerOf, 25);
      expect(c.paused, 2);
    });
  });

  group('seasonal cards', () {
    test('first ten days of Dhul Hijjah give Arafah and Eid dates', () {
      // 22 May 2026 is 5 Dhul Hijjah 1447 (Umm al-Qura) and a Friday.
      final cards = seasonalCards('2026-05-22');
      final dh = cards.firstWhere((c) => c.season == Season.dhulHijjah);
      expect(dh.day, 5);
      expect(dh.dates, ['2026-05-26', '2026-05-27']);
      expect(dh.fastDay, isTrue);
      expect(dh.key, 'dhulhijjah-1447');
      expect(cards.map((c) => c.season), contains(Season.jumuah));
      // The 10th shows no fast button; the 11th has no card.
      final tenth = seasonalCards('2026-05-27').single;
      expect((tenth.day, tenth.fastDay), (10, false));
      expect(seasonalCards('2026-05-28'), isEmpty);
    });

    test('the Hijri offset moves the season', () {
      final dh = seasonalCards(
        '2026-05-22',
        offset: 1,
      ).firstWhere((c) => c.season == Season.dhulHijjah);
      expect(dh.day, 6);
      expect(dh.dates, ['2026-05-25', '2026-05-26']);
    });

    test('Ayyam al-Bid shows the day before and on the three days', () {
      // 22 Nov 2026 is 12 Jumada al-Thani 1448.
      final before = seasonalCards('2026-11-22').single;
      expect(before.season, Season.ayyamBid);
      expect(before.fastDay, isFalse);
      expect(before.dates, ['2026-11-23', '2026-11-24', '2026-11-25']);
      final third = seasonalCards('2026-11-25').single;
      expect(third.fastDay, isTrue);
      expect(third.dates, before.dates);
      expect(third.key, before.key);
      expect(seasonalCards('2026-11-26'), isEmpty);
      expect(seasonalCards('2026-11-21'), isEmpty);
    });

    test('hidden seasons are kept short', () {
      var raw = '';
      for (var i = 0; i < 15; i++) {
        raw = hideSeason(raw, 'k$i');
      }
      final list = hiddenSeasons(raw);
      expect(list.length, 12);
      expect(list.last, 'k14');
      expect(hiddenSeasons(hideSeason('a,b', 'a')), ['b', 'a']);
    });
  });

  group('adhkar lists', () {
    test('round-trip and ignore bad data', () {
      final items = <AdhkarItem>[
        (ref: 'dhikr:subhanallah', count: 33),
        (ref: 'dua:4', count: 1),
      ];
      expect(decodeAdhkar(encodeAdhkar(items)), items);
      expect(decodeAdhkar(null), isEmpty);
      expect(decodeAdhkar('not json'), isEmpty);
      expect(decodeAdhkar('[{"ref":"dua:1","n":0},{"ref":3}]'), isEmpty);
    });

    test('reminder choice parses', () {
      expect(AdhkarReminder.parse(null), isA<ReminderOff>());
      expect(AdhkarReminder.parse('prayer'), isA<AfterPrayer>());
      expect((AdhkarReminder.parse('06:45') as AtTime).time, '06:45');
      expect(AdhkarReminder.parse('6:45'), isA<ReminderOff>());
    });
  });

  group('practice reminders', () {
    PrayerDay day(int d) => PrayerDay({
      for (final (i, p) in PrayerName.values.indexed)
        p: DateTime(2026, 10, d, 5 + i * 3),
    });
    // fajr 05:00, asr 14:00, isha 20:00.
    final now = DateTime(2026, 10, 5, 10);

    test('after Fajr, after Asr and after Isha, skipping past times', () {
      final r = practiceReminders(
        adhkar: {
          AdhkarSlot.morning: const AfterPrayer(),
          AdhkarSlot.evening: const AtTime('17:30'),
        },
        checkin: true,
        days: [day(5), day(6)],
        now: now,
      );
      expect(r.where((x) => x.at != null).map((x) => x.at), [
        DateTime(2026, 10, 6, 5, 15),
        DateTime(2026, 10, 5, 20, 30),
        DateTime(2026, 10, 6, 20, 30),
      ]);
      final daily = r.where((x) => x.time != null).single;
      expect((daily.id, daily.time), (adhkarEveningReminderId, '17:30'));

      final plan = planReminders(dailyTime: null, habits: [], practice: r);
      expect(plan.map((x) => x.id), [
        practiceReminderBase,
        practiceReminderBase + 1,
        practiceReminderBase + 2,
        adhkarEveningReminderId,
      ]);
      expect(plan.every(isPracticeReminder), isTrue);
    });

    test('nothing when everything is off', () {
      expect(
        practiceReminders(
          adhkar: const {},
          checkin: false,
          days: [day(5)],
          now: now,
        ),
        isEmpty,
      );
    });

    test('the check-in card shows from Isha until midnight', () {
      final isha = DateTime(2026, 10, 5, 19, 40);
      expect(
        inCheckinWindow(DateTime(2026, 10, 5, 19), '2026-10-05', isha),
        isFalse,
      );
      expect(
        inCheckinWindow(DateTime(2026, 10, 5, 19, 40), '2026-10-05', isha),
        isTrue,
      );
      expect(
        inCheckinWindow(DateTime(2026, 10, 5, 23, 59), '2026-10-05', isha),
        isTrue,
      );
      expect(
        inCheckinWindow(DateTime(2026, 10, 6, 0, 5), '2026-10-05', isha),
        isFalse,
      );
      expect(
        inCheckinWindow(DateTime(2026, 10, 5, 21), '2026-10-05', null),
        isFalse,
      );
    });
  });
}
