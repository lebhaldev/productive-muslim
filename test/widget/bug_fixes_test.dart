import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:nurday/app/app.dart';
import 'package:nurday/core/clock.dart';
import 'package:nurday/data/backup.dart';
import 'package:nurday/data/db/database.dart';

import '../drive_backup_test.dart' show FakeDrive;
import '../helpers.dart';
import 'app_flow_test.dart' show settle, scrollTo;

void main() {
  final now = DateTime(2026, 10, 5, 7, 12);

  Future<AppDatabase> pump(
    WidgetTester tester, {
    AppDatabase? db,
    Clock? clock,
    FakeScheduler? scheduler,
    FakeLock? lock,
    FakeAuth? google,
    http.Client? client,
    Size size = const Size(1080, 2340),
    double ratio = 2.625,
  }) async {
    final database = db ?? memoryDb();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(
          database,
          now,
          clock: clock,
          scheduler: scheduler,
          lock: lock,
          google: google,
          client: client,
        ),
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

  Future<void> resume(WidgetTester tester) async {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(tester);
  }

  testWidgets('on resume, prayer alerts are rescheduled without the ones '
      'that passed', (tester) async {
    final db = memoryDb();
    await tester.runAsync(
      () => db.putSettings({
        'prayerAlerts': 'true',
        'lat': '51.51',
        'lon': '-0.13',
        'placeName': 'London',
      }),
    );
    final clock = MutableClock(now);
    final sched = FakeScheduler();
    await pump(tester, db: db, clock: clock, scheduler: sched);
    expect(sched.synced, isNotEmpty);
    final first = sched.synced.last;

    // Back after lunch: Dhuhr has passed while Nurday was in the background.
    clock.time = DateTime(2026, 10, 5, 14, 30);
    await resume(tester);
    expect(sched.synced.length, greaterThan(1));
    final plan = sched.synced.last;
    expect(
      plan.where((r) => r.at != null).every((r) => r.at!.isAfter(clock.time)),
      isTrue,
    );
    expect(plan.length, lessThan(first.length));

    // Nothing changed since: resuming again does not re-sync.
    final count = sched.synced.length;
    await resume(tester);
    expect(sched.synced.length, count);
    await close(tester, db);
  });

  testWidgets('a journal lock without a phone screen lock can be turned off', (
    tester,
  ) async {
    final db = memoryDb();
    await tester.runAsync(() async {
      await db.saveJournal('2026-10-05', 'Private', 'Secret words', now);
      await db.putSetting('journalLock', 'true');
    });
    final lock = FakeLock(hasLock: false);
    await pump(tester, db: db, lock: lock);
    await go(tester, '/journal');
    await tester.tap(find.byKey(const Key('unlock-journal')));
    await settle(tester);
    expect(find.byKey(const Key('no-screen-lock')), findsOneWidget);
    await tester.tap(find.byKey(const Key('journal-lock-off')));
    await settle(tester);
    expect(find.text('Secret words'), findsOneWidget);
    expect(
      (await tester.runAsync(() => db.watchSettings().first))!['journalLock'],
      'false',
    );
    await close(tester, db);
  });

  testWidgets(
    'the journal lock switch turns off once the screen lock is gone',
    (tester) async {
      final db = memoryDb();
      await tester.runAsync(() => db.putSetting('journalLock', 'true'));
      await pump(tester, db: db, lock: FakeLock(hasLock: false));
      await go(tester, '/settings/privacy');
      final sw = find.byKey(const Key('journal-lock-switch'));
      await tester.tap(sw);
      await settle(tester);
      expect(tester.widget<SwitchListTile>(sw).value, isFalse);
      expect(find.textContaining('no screen lock now'), findsOneWidget);
      await close(tester, db);
    },
  );

  testWidgets('closing the reminder time picker keeps the reminder', (
    tester,
  ) async {
    final db = memoryDb();
    final id = await tester.runAsync(() async {
      final id = await db.addHabit('Walk');
      await db.setReminder(id, '18:00');
      return id;
    });
    await pump(tester, db: db);
    await go(tester, '/habits');
    Future<String?> reminder() async =>
        (await tester.runAsync(() => db.watchHabits().first))!
            .single
            .reminderTime;

    await tester.tap(find.byKey(Key('habit-menu-$id')));
    await settle(tester);
    await tester.tap(find.text('Reminder 18:00'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(await reminder(), '18:00');

    await tester.tap(find.byKey(Key('habit-menu-$id')));
    await settle(tester);
    await tester.tap(find.text('Remove reminder'));
    await settle(tester);
    expect(await reminder(), isNull);
    await close(tester, db);
  });

  testWidgets('tasbih buttons fit a small phone with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = await pump(tester, size: const Size(1080, 1920), ratio: 3);
    await go(tester, '/more/tasbih');
    await tester.scrollUntilVisible(
      find.byKey(const Key('tasbih-reset')),
      150,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    await settle(tester);
    expect(find.byKey(const Key('tasbih-undo')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('a passed finish date says so instead of a page count', (
    tester,
  ) async {
    final db = memoryDb();
    await tester.runAsync(
      () => db.putSettings({
        'khatmStart': '2026-08-01',
        'khatmGoal': '2026-09-01',
      }),
    );
    await pump(tester, db: db);
    await go(tester, '/more/quran');
    expect(find.textContaining('Finish date passed'), findsOneWidget);
    expect(find.textContaining('pages a day'), findsNothing);
    // The date picker still opens.
    await scrollTo(tester, find.byKey(const Key('khatm-goal')));
    await tester.tap(find.byKey(const Key('khatm-goal')));
    await settle(tester);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    await close(tester, db);
  });

  testWidgets('connecting Drive with a backup there asks before replacing it', (
    tester,
  ) async {
    final drive = FakeDrive();
    final old = memoryDb();
    drive.content = await tester.runAsync(() async {
      await old.addHabit('From the old phone');
      final json = await old.exportJson(now);
      await old.close();
      return json;
    });
    final before = drive.content;
    final db = await pump(tester, client: drive.client, google: FakeAuth());
    await go(tester, '/settings/backup');
    final connect = find.byKey(const Key('drive-connect'));
    await scrollTo(tester, connect);
    await tester.tap(connect);
    await settle(tester);
    expect(find.text('Backup found in Google Drive'), findsOneWidget);
    expect(drive.content, before, reason: 'nothing uploaded yet');

    await tester.tap(find.byKey(const Key('drive-found-cancel')));
    await settle(tester);
    expect(drive.content, before);
    expect(
      (await tester.runAsync(() => db.watchSettings().first))!['driveBackup'],
      isNot('true'),
    );

    await scrollTo(tester, connect);
    await tester.tap(connect);
    await settle(tester);
    await tester.tap(find.byKey(const Key('drive-found-replace')));
    await settle(tester);
    expect(jsonDecode(drive.content!)['habits'], isEmpty);
    expect(
      (await tester.runAsync(() => db.watchSettings().first))!['driveBackup'],
      'true',
    );
    await close(tester, db);
  });
}
