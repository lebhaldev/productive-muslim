import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nurday/app/app.dart';
import 'package:nurday/data/db/database.dart';
import 'package:nurday/data/reminders.dart';
import 'package:nurday/features/habits/habits_screen.dart';

import '../helpers.dart';
import 'app_flow_test.dart' show settle, scrollTo;

void main() {
  final now = DateTime(2026, 10, 5, 7, 12);

  Future<AppDatabase> pump(
    WidgetTester tester, {
    AppDatabase? db,
    FakeScheduler? scheduler,
    FakeBattery? battery,
    FakeHomeWidget? homeWidget,
  }) async {
    final database = db ?? memoryDb();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(
          database,
          now,
          scheduler: scheduler,
          battery: battery,
          homeWidget: homeWidget,
        ),
        child: const NurdayApp(),
      ),
    );
    await settle(tester);
    return database;
  }

  Future<void> close(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.runAsync(db.close);
  }

  Future<void> openPrayerSettings(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tab-Today')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('open-settings')));
    await settle(tester);
    final row = find.byKey(const Key('settings-prayer'));
    await scrollTo(tester, row);
    await tester.tap(row);
    await settle(tester);
  }

  Future<Map<String, String>> saved(WidgetTester tester, AppDatabase db) async {
    final rows = await tester.runAsync(() => db.select(db.settings).get());
    return {for (final r in rows!) r.key: r.value};
  }

  testWidgets('each prayer can use the adhan, with an early reminder', (
    tester,
  ) async {
    final db = memoryDb();
    await tester.runAsync(() async {
      await db.putSetting('city', 'London');
      await db.putSetting('prayerAlerts', 'true');
    });
    final sched = FakeScheduler();
    await pump(tester, db: db, scheduler: sched);
    await openPrayerSettings(tester);

    await scrollTo(tester, find.byKey(const Key('prayer-sounds')));
    expect(find.text('Notification sound for all prayers'), findsOneWidget);
    await tester.tap(find.byKey(const Key('prayer-sounds')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('alert-fajr')));
    await tester.tap(find.byKey(const Key('alert-fajr')));
    await settle(tester);
    await tester.tap(find.text('Adhan sound').last);
    await settle(tester);
    expect(find.text('Different for each prayer'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('prayer-before')));
    await tester.tap(find.byKey(const Key('prayer-before')));
    await settle(tester);
    await tester.tap(find.text('10 minutes before').last);
    await settle(tester);

    final m = await saved(tester, db);
    expect(m['alert_fajr'], 'adhan');
    expect(m['prayerBefore'], '10');

    // The scheduled plan follows: Fajr sounds the adhan, with early ones.
    final plan = sched.synced.last;
    expect(plan.where((r) => r.kind == ReminderKind.prayerAdhan), isNotEmpty);
    expect(plan.where((r) => r.kind == ReminderKind.prayerBefore), isNotEmpty);

    await scrollTo(tester, find.byKey(const Key('test-adhan')));
    await tester.tap(find.byKey(const Key('test-adhan')));
    await settle(tester);
    expect(sched.adhanTests, 1);
    await close(tester, db);
  });

  testWidgets('the battery card opens Android settings for Nurday', (
    tester,
  ) async {
    final db = memoryDb();
    await tester.runAsync(() => db.putSetting('prayerAlerts', 'true'));
    final battery = FakeBattery();
    await pump(tester, db: db, battery: battery);
    await openPrayerSettings(tester);
    await scrollTo(tester, find.byKey(const Key('open-battery')));
    expect(find.text('If alerts are late or missing'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-battery')));
    await settle(tester);
    expect(battery.opened, 1);
    await close(tester, db);
  });

  testWidgets('no battery button once Nurday runs without limits', (
    tester,
  ) async {
    final db = memoryDb();
    await tester.runAsync(() => db.putSetting('prayerAlerts', 'true'));
    await pump(tester, db: db, battery: FakeBattery(free: true));
    await openPrayerSettings(tester);
    await scrollTo(tester, find.byKey(const Key('battery-card')));
    expect(find.byKey(const Key('open-battery')), findsNothing);
    expect(
      find.text('Nurday already runs without battery limits.'),
      findsOneWidget,
    );
    await close(tester, db);
  });

  testWidgets('Morocco uses the Habous method and explains the timetable', (
    tester,
  ) async {
    final db = memoryDb();
    await tester.runAsync(() async {
      await db.putSetting('lat', '33.57');
      await db.putSetting('lon', '-7.59');
      await db.putSetting('placeName', 'Casablanca');
      await db.putSetting('countryCode', 'MA');
    });
    await pump(tester, db: db);
    await openPrayerSettings(tester);
    expect(find.text('Morocco (Habous)'), findsOneWidget);
    expect(
      find.textContaining("may differ by a few minutes from the Ministry's"),
      findsOneWidget,
    );
    await close(tester, db);
  });

  testWidgets('the habits and Ramadan widgets get their data', (tester) async {
    final widget = FakeHomeWidget();
    final db = memoryDb();
    await tester.runAsync(() async {
      await db.putSetting('city', 'London');
      final id = await db.addHabit('Walk');
      await db.addHabit('Read');
      await db.toggleCompletion(id, '2026-10-05');
    });
    await pump(tester, db: db, homeWidget: widget);
    final last = widget.writes.last;
    expect(last['hb_title'], "Today's habits");
    expect(last['hb_count'], '1 of 2 habits done today');
    expect(last['hb_reset'], '0 of 2 habits done today');
    expect(last['hb_until'], '${DateTime(2026, 10, 6).millisecondsSinceEpoch}');
    // 5 October 2026 is not in Ramadan: the countdown is to each prayer.
    final events = jsonDecode(last['rd_events']!) as List;
    expect(events, hasLength(10));
    expect(events.first['h'], 'Next prayer');
    await close(tester, db);
  });

  testWidgets('tapping the habits widget opens Habits', (tester) async {
    final widget = FakeHomeWidget();
    final db = await pump(tester, homeWidget: widget);
    expect(find.byType(HabitsScreen), findsNothing);
    widget.taps.add(Uri.parse('nurday://habits'));
    await settle(tester);
    expect(find.byType(HabitsScreen), findsOneWidget);
    await close(tester, db);
  });
}
