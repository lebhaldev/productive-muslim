import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nurday/app/app.dart';
import 'package:nurday/core/sadaqah.dart';
import 'package:nurday/data/db/database.dart';

import '../helpers.dart';
import 'app_flow_test.dart' show settle, scrollTo;

void main() {
  final now = DateTime(2026, 12, 13, 9);

  Future<AppDatabase> pump(WidgetTester tester, {String? lang}) async {
    final db = memoryDb();
    await tester.runAsync(() async {
      await db.putSetting('countryCode', 'MA');
      if (lang != null) await db.putSetting('language', lang);
    });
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
    return db;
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

  Future<SadaqahBook> saved(WidgetTester tester, AppDatabase db) async {
    final s = await tester.runAsync(() => db.watchSettings().first);
    return decodeSadaqah(s![sadaqahSettingKey]);
  }

  Future<void> logGift(
    WidgetTester tester, {
    String? existing,
    String? name,
    String? group,
    required String amount,
  }) async {
    await scrollTo(tester, find.byKey(const Key('sadaqah-add')));
    await tester.tap(find.byKey(const Key('sadaqah-add')));
    await settle(tester);
    if (existing != null) {
      await tester.tap(find.byKey(Key('sadaqah-to-$existing')));
      await settle(tester);
    } else {
      await tester.enterText(find.byKey(const Key('sadaqah-new-name')), name!);
      if (group != null) {
        await tester.enterText(
          find.byKey(const Key('sadaqah-new-group')),
          group,
        );
      }
    }
    await tester.enterText(find.byKey(const Key('sadaqah-amount')), amount);
    await tester.ensureVisible(find.byKey(const Key('sadaqah-save')));
    await tester.tap(find.byKey(const Key('sadaqah-save')));
    await settle(tester);
  }

  testWidgets('log gifts, see totals, table and who received them', (
    tester,
  ) async {
    final db = await pump(tester);
    await go(tester, '/more');
    await scrollTo(tester, find.byKey(const Key('more-sadaqah')));
    await tester.tap(find.byKey(const Key('more-sadaqah')));
    await settle(tester);
    expect(find.text('Keep track of what you give'), findsOneWidget);

    // An empty amount is refused with a plain message.
    await tester.tap(find.byKey(const Key('sadaqah-add')));
    await settle(tester);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('sadaqah-currency')))
          .controller!
          .text,
      'MAD',
    );
    await tester.enterText(find.byKey(const Key('sadaqah-new-name')), 'Aunt');
    await tester.tap(find.byKey(const Key('sadaqah-save')));
    await settle(tester);
    expect(find.text('Enter an amount, like 50'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);

    await logGift(tester, name: 'Aunt', group: 'Family', amount: '100');
    var book = await saved(tester, db);
    expect(book.recipients.single.group, 'Family');
    expect(book.gifts.single.amount, 100);
    expect(book.gifts.single.day, '2026-12-13');
    expect(book.gifts.single.currency, 'MAD');

    final aunt = book.recipients.single.id;
    await logGift(tester, existing: aunt, amount: '٢٥٫٥');
    await logGift(tester, name: 'Local mosque', amount: '30');
    book = await saved(tester, db);
    expect(book.gifts.map((g) => g.amount), containsAll([100, 25.5, 30]));

    expect(find.byKey(const Key('sadaqah-chart')), findsOneWidget);
    expect(find.text('155.50 MAD'), findsWidgets);
    expect(find.text('December 2026'), findsWidgets);
    await scrollTo(tester, find.byKey(const Key('sadaqah-breakdown')));
    expect(find.byKey(const Key('sadaqah-share-Aunt')), findsOneWidget);
    expect(find.text('125.50 MAD'), findsOneWidget);

    // By group puts the mosque under "No group".
    await tester.tap(find.text('By group'));
    await settle(tester);
    expect(find.byKey(const Key('sadaqah-share-Family')), findsOneWidget);
    expect(find.byKey(const Key('sadaqah-share-No group')), findsOneWidget);

    // An older month in the chart shows nothing in the breakdown.
    await tester.scrollUntilVisible(
      find.byKey(const Key('sadaqah-bar-0')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('sadaqah-bar-0')));
    await settle(tester);
    expect(find.text('July 2026'), findsWidgets);
    expect(find.text('Nothing logged in this period.'), findsOneWidget);

    // Year view.
    await tester.ensureVisible(find.text('Year'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Year'));
    await settle(tester);
    expect(find.text('155.50 MAD'), findsWidgets);

    // Deleting a gift.
    final first = book.gifts.first.id;
    await scrollTo(tester, find.byKey(Key('sadaqah-gift-$first')));
    await tester.tap(find.byKey(Key('sadaqah-gift-$first')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('sadaqah-gift-delete')));
    await settle(tester);
    book = await saved(tester, db);
    expect(book.gifts.length, 2);
    await close(tester, db);
  });

  testWidgets('in Arabic the screen runs right to left', (tester) async {
    final db = await pump(tester, lang: 'ar');
    await tester.runAsync(
      () => db.putSetting(
        sadaqahSettingKey,
        encodeSadaqah(
          const SadaqahBook(
            recipients: [SadaqahRecipient(id: 'r1', name: 'عائلتي')],
          ).withGift(
            const SadaqahGift(
              id: 'g1',
              recipientId: 'r1',
              amount: 40,
              currency: 'MAD',
              day: '2026-12-10',
            ),
          ),
        ),
      ),
    );
    await go(tester, '/more/sadaqah');
    final chart = find.byKey(const Key('sadaqah-chart'));
    expect(chart, findsOneWidget);
    expect(Directionality.of(tester.element(chart)), TextDirection.rtl);
    // The newest month is the leftmost bar in right-to-left.
    final oldest = tester.getCenter(find.byKey(const Key('sadaqah-bar-0')));
    final newest = tester.getCenter(find.byKey(const Key('sadaqah-bar-5')));
    expect(newest.dx, lessThan(oldest.dx));
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });
}
