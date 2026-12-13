import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nurday/app/app.dart';
import 'package:nurday/core/day_key.dart';
import 'package:nurday/core/practice.dart';
import 'package:nurday/data/db/database.dart';
import 'package:nurday/data/reminders.dart';
import 'package:nurday/features/today/today_screen.dart' show MoodDot;

import '../helpers.dart';
import 'app_flow_test.dart' show settle, scrollTo;

void main() {
  Future<AppDatabase> pump(
    WidgetTester tester,
    DateTime at, {
    AppDatabase? db,
    FakeScheduler? scheduler,
    bool located = false,
  }) async {
    final database = db ?? memoryDb();
    if (located) {
      await tester.runAsync(() async {
        await database.putSetting('lat', '51.51');
        await database.putSetting('lon', '-0.13');
        await database.putSetting('placeName', 'Fixture Town');
      });
    }
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(database, at, scheduler: scheduler),
        child: const NurdayApp(),
      ),
    );
    await settle(tester);
    return database;
  }

  Future<void> go(WidgetTester tester, String path) async {
    GoRouter.of(tester.element(find.byType(Scaffold).last)).go(path);
    await settle(tester);
  }

  Future<void> close(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.runAsync(db.close);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await scrollTo(tester, f);
    await tester.tap(f);
    await settle(tester);
  }

  Future<Map<String, String>> settings(WidgetTester tester, AppDatabase db) =>
      tester.runAsync(() => db.watchSettings().first).then((m) => m!);

  group('morning and evening adhkar', () {
    final monday = DateTime(2026, 10, 5, 7, 12);

    testWidgets('lists are built from Tasbih phrases and duas, then counted', (
      tester,
    ) async {
      final db = memoryDb();
      final duaId = await tester.runAsync(
        () => db.addDua('[ my own dua ]', null, monday),
      );
      final sched = FakeScheduler();
      await pump(tester, monday, db: db, scheduler: sched);
      await go(tester, '/more');
      expect(find.byKey(const Key('more-adhkar')), findsOneWidget);
      await tap(tester, find.byKey(const Key('more-adhkar')));
      expect(find.text('Morning and evening'), findsOneWidget);
      expect(find.text('Nothing chosen yet'), findsNWidgets(2));

      // Pick a phrase and the dua; set the phrase to three times.
      await tap(tester, find.byKey(const Key('adhkar-edit-morning')));
      await tap(tester, find.byKey(const Key('adhkar-pick-dhikr:istighfar')));
      await tap(tester, find.byKey(Key('adhkar-pick-dua:$duaId')));
      await tap(tester, find.text('×33'));
      await tester.tap(find.text('×3').last);
      await settle(tester);
      expect(decodeAdhkar((await settings(tester, db))['adhkarMorning']), [
        (ref: 'dhikr:istighfar', count: 3),
        (ref: 'dua:$duaId', count: 1),
      ]);
      await tap(tester, find.byKey(const Key('adhkar-edit-done')));
      expect(find.text('2 lines'), findsOneWidget);

      // Reminder after Fajr.
      await tap(tester, find.text('After Fajr'));
      expect((await settings(tester, db))['adhkarMorningReminder'], 'prayer');

      // Walk through: the phrase with its bundled reference, then the dua.
      await tap(tester, find.byKey(const Key('adhkar-start-morning')));
      expect(find.text('Line 1 of 2'), findsOneWidget);
      expect(find.text('[ fixture dhikr two ]'), findsOneWidget);
      expect(find.text('[ fixture hadith text ]'), findsOneWidget);
      expect(find.textContaining('Sahih al-Bukhari'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tap(tester, find.byKey(const Key('adhkar-tap')));
      }
      expect(find.text('Line 2 of 2'), findsOneWidget);
      expect(find.text('[ my own dua ]'), findsOneWidget);
      await tap(tester, find.byKey(const Key('adhkar-tap')));
      expect(find.byKey(const Key('adhkar-finished')), findsOneWidget);
      // Phrase counts join the day's Tasbih totals.
      expect(await tester.runAsync(() => db.watchDhikr('2026-10-05').first), {
        'istighfar': 3,
      });
      expect((await settings(tester, db))['adhkarMorningDone'], '2026-10-05');
      await tap(tester, find.byKey(const Key('adhkar-back')));
      expect(find.text('Done today'), findsOneWidget);
      await close(tester, db);
    });

    testWidgets('a set time reminder repeats daily', (tester) async {
      final db = memoryDb();
      final sched = FakeScheduler();
      await tester.runAsync(
        () => db.putSetting('adhkarEveningReminder', '17:30'),
      );
      await pump(tester, monday, db: db, scheduler: sched);
      final plan = sched.synced.last;
      final r = plan.firstWhere((r) => r.id == adhkarEveningReminderId);
      expect((r.time, r.at), ('17:30', null));
      await go(tester, '/more/adhkar');
      expect(find.byKey(const Key('adhkar-time-evening')), findsOneWidget);
      expect(find.text('At 17:30'), findsOneWidget);
      await close(tester, db);
    });
  });

  group('paused days', () {
    // Friday: the weekly recap covers this week.
    final friday = DateTime(2026, 10, 9, 9);

    testWidgets('pausing today leaves counts and shows a quiet marker', (
      tester,
    ) async {
      final db = memoryDb();
      await tester.runAsync(() async {
        final id = await db.addHabit('Read Quran');
        for (var d = 4; d <= 8; d++) {
          await db.toggleCompletion(id, '2026-10-0$d');
        }
        for (final p in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) {
          await db.togglePrayer('2026-10-08', p, friday);
        }
      });
      await pump(tester, friday, db: db);
      const label = 'Pause today: travel, illness, or a break from prayer';
      await scrollTo(tester, find.text(label));
      expect(find.text('5 of 7 days'), findsOneWidget);
      await tap(tester, find.text(label));
      expect(find.text('Paused today'), findsOneWidget);
      expect(find.text('5 of 6 days'), findsOneWidget);
      expect(find.textContaining('missed'), findsNothing);
      expect(await tester.runAsync(() => db.watchExcusedDays().first), {
        '2026-10-09',
      });

      await go(tester, '/habits');
      expect(find.byKey(const Key('habits-today-count')), findsOneWidget);
      expect(find.text('Paused today'), findsOneWidget);
      expect(find.text('5 of the last 6 days'), findsOneWidget);

      await go(tester, '/more/calendar');
      expect(find.byKey(const Key('calendar-paused')), findsOneWidget);
      expect(find.text('Paused day · left out of counts'), findsOneWidget);

      await go(tester, '/more/reflect');
      expect(
        find.byKey(const Key('reflect-paused-2026-10-09')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('reflect-paused')), findsOneWidget);
      // Weekly recap: habits 5 of 6 days, prayers of the six days that count.
      expect(find.text('5 of 6 days'), findsOneWidget);
      expect(find.text('5 of 30'), findsOneWidget);
      expect(find.byKey(const Key('weekly-paused')), findsOneWidget);
      // 30-day check-offs leave the paused day out too.
      await scrollTo(tester, find.text('5 of 29 days'));
      expect(find.text('5 of 29 days'), findsOneWidget);
      expect(find.textContaining('missed'), findsNothing);
      await close(tester, db);
    });
  });

  group('night check-in', () {
    testWidgets(
      'after Isha on a Friday it logs the day and ends with a recap',
      (tester) async {
        final friday = DateTime(2026, 10, 9, 21, 30);
        final db = memoryDb();
        final habit = await tester.runAsync(() => db.addHabit('Walk'));
        final sched = FakeScheduler();
        await pump(tester, friday, db: db, scheduler: sched, located: true);
        final card = find.byKey(const Key('checkin-card'));
        await scrollTo(tester, card);
        expect(card, findsOneWidget);
        await tap(tester, find.byKey(const Key('checkin-open')));
        expect(find.text('Night check-in'), findsOneWidget);

        await tap(tester, find.byKey(const Key('checkin-prayer-fajr')));
        await tap(tester, find.byKey(const Key('checkin-prayer-isha')));
        await tap(tester, find.byKey(Key('checkin-habit-$habit')));
        await tap(tester, find.byType(MoodDot).at(3));
        await scrollTo(tester, find.byKey(const Key('checkin-gratitude')));
        await tester.enterText(
          find.byKey(const Key('checkin-gratitude')),
          'A quiet evening',
        );
        await tap(tester, find.byKey(const Key('checkin-reminder')));
        final plan = sched.synced.last;
        expect(plan.where((r) => r.title == 'Night check-in'), isNotEmpty);
        expect(
          plan
              .where((r) => r.title == 'Night check-in')
              .every(isPracticeReminder),
          isTrue,
        );

        await tap(tester, find.byKey(const Key('checkin-done')));
        expect(find.byKey(const Key('weekly-review')), findsOneWidget);
        expect(find.text('Done for today'), findsOneWidget);

        const today = '2026-10-09';
        await tester.runAsync(() async {
          final logs = await db.watchPrayerLogs().first;
          expect(
            logs.where((l) => l.dayKey == today).map((l) => l.prayer).toSet(),
            {'fajr', 'isha'},
          );
          final moods = await db.watchMoods().first;
          expect(moods.single.value, 3);
          final j = (await db.watchJournals().first).single;
          expect(gratitudeLines(j), ['A quiet evening']);
          final done = await db.watchCompletions().first;
          expect(done.single.dayKey, today);
        });
        expect((await settings(tester, db))['checkinDone'], today);

        await tap(tester, find.byKey(const Key('checkin-back')));
        expect(find.byKey(const Key('checkin-card')), findsNothing);
        await close(tester, db);
      },
    );

    testWidgets('no card before Isha; Done goes back to Today on other days', (
      tester,
    ) async {
      final db = memoryDb();
      await tester.runAsync(() async {
        await db.saveJournal(
          '2026-10-05',
          '',
          'Body',
          DateTime(2026, 10, 5),
          gratitude: ['First', 'Second'],
        );
      });
      await pump(tester, DateTime(2026, 10, 5, 12), db: db, located: true);
      expect(find.byKey(const Key('checkin-card')), findsNothing);
      await close(tester, db);

      final db2 = memoryDb();
      await tester.runAsync(() async {
        await db2.saveJournal(
          '2026-10-05',
          '',
          'Body',
          DateTime(2026, 10, 5),
          gratitude: ['First', 'Second'],
        );
      });
      await pump(tester, DateTime(2026, 10, 5, 22), db: db2, located: true);
      await go(tester, '/more/checkin');
      expect(find.text('First'), findsOneWidget, reason: 'prefilled');
      await scrollTo(tester, find.byKey(const Key('checkin-gratitude')));
      await tester.enterText(
        find.byKey(const Key('checkin-gratitude')),
        'Changed',
      );
      await tap(tester, find.byKey(const Key('checkin-done')));
      expect(find.byKey(const Key('weekly-review')), findsNothing);
      expect(find.byKey(const Key('open-settings')), findsOneWidget);
      final j = await tester.runAsync(
        () => db2.watchJournals().first.then((l) => l.single),
      );
      expect(gratitudeLines(j), ['Changed', 'Second']);
      expect(j!.body, 'Body');
      await close(tester, db2);
    });
  });

  group('seasonal cards', () {
    testWidgets('Dhul Hijjah and Jumu\'ah cards, fast log, hide and setting', (
      tester,
    ) async {
      // Friday 22 May 2026 is 5 Dhul Hijjah 1447.
      final at = DateTime(2026, 5, 22, 8);
      final db = await pump(tester, at, located: true);
      final dh = find.byKey(const Key('season-dhulHijjah'));
      await scrollTo(tester, dh);
      expect(find.text('Dhul Hijjah · day 5 of 10'), findsOneWidget);
      expect(find.text('Day of Arafah'), findsOneWidget);
      expect(find.text('Tue 26 May'), findsOneWidget);
      expect(find.text('Wed 27 May'), findsOneWidget);
      await tap(tester, find.byKey(const Key('season-dhulHijjah-fast')));
      expect(await tester.runAsync(() => db.watchFasts().first), {
        '2026-05-22': 'fast',
      });
      expect(find.text('Fast logged · Undo'), findsWidgets);

      expect(find.text("Today is Jumu'ah"), findsOneWidget);
      expect(find.byKey(const Key('season-jumuah-dhuhr')), findsOneWidget);
      await tap(tester, find.byKey(const Key('season-jumuah-hide')));
      expect(find.byKey(const Key('season-jumuah')), findsNothing);
      expect((await settings(tester, db))['seasonHidden'], 'jumuah-2026-05-22');
      await tester.scrollUntilVisible(
        dh,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(dh, findsOneWidget);

      // Settings → Content turns seasonal cards off.
      await go(tester, '/settings/content');
      await tap(tester, find.byKey(const Key('seasonal-cards')));
      expect((await settings(tester, db))['seasonalCards'], 'false');
      await go(tester, '/today');
      expect(dh, findsNothing);
      await close(tester, db);
    });

    testWidgets('the Eid day shows dates but no fast button', (tester) async {
      final db = await pump(tester, DateTime(2026, 5, 27, 8), located: true);
      await scrollTo(tester, find.byKey(const Key('season-dhulHijjah')));
      expect(find.text('Dhul Hijjah · day 10 of 10'), findsOneWidget);
      expect(find.byKey(const Key('season-dhulHijjah-fast')), findsNothing);
      await close(tester, db);
    });

    testWidgets('Ayyam al-Bid shows the day before, then with Log a fast', (
      tester,
    ) async {
      // 22 Nov 2026 is 12 Jumada al-Thani 1448.
      var db = await pump(tester, DateTime(2026, 11, 22, 8));
      await scrollTo(tester, find.byKey(const Key('season-ayyamBid')));
      expect(find.text('Ayyam al-Bid'), findsOneWidget);
      expect(
        find.text('13th, 14th and 15th: Mon 23 Nov, Tue 24 Nov, Wed 25 Nov'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('season-ayyamBid-fast')), findsNothing);
      await tap(tester, find.byKey(const Key('season-ayyamBid-hide')));
      expect(find.byKey(const Key('season-ayyamBid')), findsNothing);
      // Hidden for the season: still hidden on the 13th.
      final hidden = (await settings(tester, db))['seasonHidden']!;
      await close(tester, db);

      db = memoryDb();
      await tester.runAsync(() => db.putSetting('seasonHidden', hidden));
      await pump(tester, DateTime(2026, 11, 23, 8), db: db);
      expect(find.byKey(const Key('season-ayyamBid')), findsNothing);
      await close(tester, db);

      db = await pump(tester, DateTime(2026, 11, 23, 8));
      await scrollTo(tester, find.byKey(const Key('season-ayyamBid-fast')));
      await tap(tester, find.byKey(const Key('season-ayyamBid-fast')));
      expect(await tester.runAsync(() => db.watchFasts().first), {
        '2026-11-23': 'fast',
      });
      await close(tester, db);
    });
  });

  test('day keys used above are the Fridays the cards expect', () {
    expect(parseDayKey('2026-05-22').weekday, DateTime.friday);
    expect(parseDayKey('2026-10-09').weekday, DateTime.friday);
  });
}
