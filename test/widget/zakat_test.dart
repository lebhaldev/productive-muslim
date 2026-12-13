import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nurday/app/app.dart';
import 'package:nurday/data/db/database.dart';

import '../helpers.dart';
import 'app_flow_test.dart' show settle;

void main() {
  final now = DateTime(2026, 10, 5, 7, 12);

  /// Scrolls the screen down, or back up, until [finder] is in view.
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final list = find.byType(Scrollable).first;
    if (finder.evaluate().isEmpty) {
      try {
        await tester.scrollUntilVisible(finder, 200, scrollable: list);
      } on StateError {
        await tester.scrollUntilVisible(finder, -200, scrollable: list);
      }
    }
    await tester.ensureVisible(finder.first);
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<AppDatabase> pump(WidgetTester tester, {double scale = 1}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(db, now),
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: const NurdayApp(),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('tab-More')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('more-zakat')));
    await tester.tap(find.byKey(const Key('more-zakat')));
    await settle(tester);
    return db;
  }

  Future<void> enter(WidgetTester tester, String field, String text) async {
    final f = find.byKey(Key('zakat-$field'));
    await scrollTo(tester, f);
    await tester.enterText(f, text);
    // A focused field scrolls itself back into view; let it go.
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
  }

  Future<String?> saved(WidgetTester tester, AppDatabase db) =>
      tester.runAsync<String?>(() async {
        final rows = await (db.select(
          db.settings,
        )..where((s) => s.key.equals('zakat'))).get();
        return rows.isEmpty ? null : rows.single.value;
      });

  Future<void> done(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.runAsync(db.close);
  }

  testWidgets('works out zakat against nisab, with debts and the year', (
    tester,
  ) async {
    final db = await pump(tester);
    expect(find.text('Zakat calculator'), findsOneWidget);
    final scholar = find.textContaining(
      'Ask a scholar you trust about your situation',
    );
    await scrollTo(tester, scholar);
    expect(scholar, findsOneWidget);
    expect(
      find.textContaining('85 g of gold or 595 g of silver. Zakat is 2.5% of'),
      findsOneWidget,
    );

    await enter(tester, 'goldPrice', '1000');
    await scrollTo(tester, find.byKey(const Key('zakat-nisab')));
    expect(find.text('Nisab: 85,000.00'), findsOneWidget);

    await enter(tester, 'cash', '50000');
    await scrollTo(tester, find.byKey(const Key('zakat-result')));
    expect(find.byKey(const Key('zakat-below')), findsOneWidget);

    await enter(tester, 'cash', '120000');
    await scrollTo(tester, find.byKey(const Key('zakat-result')));
    expect(find.byKey(const Key('zakat-would-be')), findsOneWidget);
    expect(find.textContaining('3,000.00'), findsOneWidget);

    // The switch sits just above the result; scroll back up to it.
    final year = find.byKey(const Key('zakat-year'));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await settle(tester);
    await tester.ensureVisible(year);
    await settle(tester);
    await tester.tap(year);
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('zakat-due')));
    expect(
      tester.widget<Text>(find.byKey(const Key('zakat-due'))).data,
      '3,000.00',
    );

    // Debts are taken away: 120,000 − 40,000 is below 85,000.
    await enter(tester, 'debts', '40000');
    await scrollTo(tester, find.byKey(const Key('zakat-result')));
    expect(find.byKey(const Key('zakat-below')), findsOneWidget);

    // Silver basis: 595 g at 10 is 5,950, so 80,000 is above it.
    await enter(tester, 'silverPrice', '10');
    await scrollTo(tester, find.byKey(const Key('zakat-basis')));
    await tester.tap(find.textContaining('Silver (595 g)'));
    await settle(tester);
    expect(find.text('Nisab: 5,950.00'), findsOneWidget);
    await scrollTo(tester, find.byKey(const Key('zakat-due')));
    expect(
      tester.widget<Text>(find.byKey(const Key('zakat-due'))).data,
      '2,000.00',
    );

    // Remembered on the phone, then cleared.
    final raw = await saved(tester, db);
    expect(raw, contains('"cash":"120000"'));
    expect(raw, contains('"basis":"silver"'));
    await scrollTo(tester, find.byKey(const Key('zakat-clear')));
    await tester.tap(find.byKey(const Key('zakat-clear')));
    await settle(tester);
    expect(await saved(tester, db), '');
    await scrollTo(tester, find.byKey(const Key('zakat-cash')));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('zakat-cash')))
          .controller!
          .text,
      isEmpty,
    );
    await done(tester, db);
  });

  testWidgets('saved values come back when the screen opens', (tester) async {
    final db = memoryDb();
    await tester.runAsync(
      () => db
          .into(db.settings)
          .insert(
            SettingsCompanion.insert(
              key: 'zakat',
              value: '{"cash":"9000","goldPrice":"100","yearPassed":true}',
            ),
          ),
    );
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(db, now),
        child: const NurdayApp(),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('tab-More')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('more-zakat')));
    await tester.tap(find.byKey(const Key('more-zakat')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('zakat-due')));
    expect(
      tester.widget<Text>(find.byKey(const Key('zakat-due'))).data,
      '225.00',
    );
    await done(tester, db);
  });

  testWidgets('an entry that is not a number says so', (tester) async {
    final db = await pump(tester);
    await enter(tester, 'cash', '12a');
    expect(find.text('Enter a number, like 1250.50'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('fits at 200% text size', (tester) async {
    final db = await pump(tester, scale: 2);
    expect(tester.takeException(), isNull);
    await enter(tester, 'goldPrice', '1000');
    await enter(tester, 'cash', '200000');
    await scrollTo(tester, find.byKey(const Key('zakat-clear')));
    expect(tester.takeException(), isNull);
    await done(tester, db);
  });
}
