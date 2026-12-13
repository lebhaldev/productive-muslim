import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurday/app/app.dart';
import 'package:nurday/app/theme.dart';
import 'package:nurday/data/content/mushaf.dart';
import 'package:nurday/data/db/database.dart';

import '../helpers.dart';
import 'app_flow_test.dart' show settle, scrollTo;

/// The fixture API, plus whole surahs with their translation; counts how
/// often a surah's text was fetched.
class SurahHttp {
  SurahHttp({this.online = true});
  final bool online;
  int surahFetches = 0;

  late final http.Client client = MockClient((req) async {
    if (!online) throw const SocketException('offline');
    if (RegExp(r'^/v1/surah/\d+/editions/').hasMatch(req.url.path)) {
      surahFetches++;
      return http.Response.bytes(
        utf8.encode(fixture('alquran_cloud_surah_editions.json')),
        200,
      );
    }
    return fakeHttp().get(req.url);
  });
}

void main() {
  final now = DateTime(2026, 10, 5, 7, 12);

  Future<void> pump(
    WidgetTester tester,
    AppDatabase db, {
    http.Client? client,
    FakePlayer? player,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(db, now, client: client, player: player),
        child: const NurdayApp(),
      ),
    );
    await settle(tester);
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

  Future<void> toTop(WidgetTester tester) async {
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await settle(tester);
  }

  Color? tileColor(WidgetTester tester, int ayah) {
    final box = tester.widget<AnimatedContainer>(
      find
          .ancestor(
            of: find.byKey(Key('mushaf-arabic-$ayah')),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    return (box.decoration as BoxDecoration?)?.color;
  }

  test('a surah keeps the text exactly as AlQuran Cloud sent it', () {
    final body = jsonDecode(
      fixture('alquran_cloud_surah_editions.json'),
    ) as Map<String, dynamic>;
    // Odd spacing must survive untouched: nothing is trimmed or normalised.
    ((body['data'] as List)[0]['ayahs'] as List)[0]['text'] =
        '  [ fixture  arabic ]‏ ';
    final s = MushafClient.parse(body, 'en.sahih');
    expect(s.ayahs.first.arabic, '  [ fixture  arabic ]‏ ');
    expect(s.ayahs.map((a) => a.number), [1, 2, 3]);
    expect(s.ayahs[2].translation, '[ fixture translation 1:3 ]');
    expect(s.translator, 'Saheeh International');
    final again = MushafSurah.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
    );
    expect(again.ayahs.first.arabic, s.ayahs.first.arabic);
  });

  testWidgets('the surah list opens a surah with its ayahs and credits', (
    tester,
  ) async {
    final db = memoryDb();
    await pump(tester, db, client: SurahHttp().client);
    await go(tester, '/more');
    await scrollTo(tester, find.byKey(const Key('more-mushaf')));
    await tester.tap(find.byKey(const Key('more-mushaf')));
    await settle(tester);
    expect(find.text('Read the Quran'), findsOneWidget);
    expect(find.text('3 ayat'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mushaf-surah-1')));
    await settle(tester);

    for (final n in [1, 2, 3]) {
      await scrollTo(tester, find.text('[ fixture arabic 1:$n ]'));
      expect(find.text('[ fixture translation 1:$n ]'), findsOneWidget);
    }
    await scrollTo(tester, find.byKey(const Key('mushaf-credits')));
    expect(
      find.text('Translation: Saheeh International, via AlQuran Cloud.'),
      findsOneWidget,
    );

    // Translations can be hidden; the Arabic stays.
    await toTop(tester);
    await tester.tap(find.byKey(const Key('mushaf-translation')));
    await settle(tester);
    expect(find.text('[ fixture translation 1:1 ]'), findsNothing);
    expect(find.text('[ fixture arabic 1:1 ]'), findsOneWidget);
    expect(
      await tester.runAsync(
        () async => (await db.watchSettings().first)['mushafTranslation'],
      ),
      'false',
    );

    // Text size goes up and is remembered.
    await tester.tap(find.byTooltip('Larger text'));
    await settle(tester);
    final arabic = tester.widget<Text>(
      find.byKey(const Key('mushaf-arabic-1')),
    );
    expect(arabic.style!.fontSize, 32);
    await close(tester, db);
  });

  testWidgets('a surah read once opens again without a connection', (
    tester,
  ) async {
    final db = memoryDb();
    final online = SurahHttp();
    await pump(tester, db, client: online.client);
    await go(tester, '/more/mushaf/1');
    expect(find.text('[ fixture arabic 1:1 ]'), findsOneWidget);
    expect(online.surahFetches, 1);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);

    final offline = SurahHttp(online: false);
    await pump(tester, db, client: offline.client);
    await go(tester, '/more/mushaf/1');
    expect(find.text('[ fixture arabic 1:1 ]'), findsOneWidget);
    expect(find.text('[ fixture translation 1:1 ]'), findsOneWidget);
    expect(find.byKey(const Key('mushaf-retry')), findsNothing);

    // A surah never opened says it needs a connection once.
    await go(tester, '/more/mushaf/2');
    expect(find.byKey(const Key('mushaf-retry')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('playing from an ayah highlights the ayah being recited', (
    tester,
  ) async {
    final db = memoryDb();
    final player = FakePlayer();
    await pump(tester, db, client: SurahHttp().client, player: player);
    await go(tester, '/more/mushaf/1');
    expect(tileColor(tester, 2), isNot(AppColors.sage200));

    await tester.tap(find.byKey(const Key('mushaf-play-2')));
    await settle(tester);
    expect(player.urls, hasLength(3));
    expect(player.state.queueId, 'surah:1');
    expect(player.state.index, 1);
    expect(tileColor(tester, 2), AppColors.sage200);
    await toTop(tester);
    expect(find.text('Ayah 2 of 3'), findsOneWidget);
    expect(tileColor(tester, 1), isNot(AppColors.sage200));

    await player.next();
    await settle(tester);
    expect(tileColor(tester, 3), AppColors.sage200);
    expect(tileColor(tester, 2), isNot(AppColors.sage200));
    expect(
      await tester.runAsync(
        () async => (await db.watchSettings().first)['mushafLast'],
      ),
      '1:3',
    );

    // The list offers to continue where reading stopped.
    await go(tester, '/more/mushaf');
    expect(find.text('Fixture One · ayah 3'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('in Arabic the reader runs right to left', (tester) async {
    final db = memoryDb();
    await tester.runAsync(() => db.putSetting('language', 'ar'));
    await pump(tester, db, client: SurahHttp().client);
    await go(tester, '/more/mushaf/1');
    final arabic = find.byKey(const Key('mushaf-arabic-1'));
    expect(arabic, findsOneWidget);
    expect(Directionality.of(tester.element(arabic)), TextDirection.rtl);
    expect(tester.widget<Text>(arabic).textDirection, TextDirection.rtl);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('mushaf-translation-1')))
          .textDirection,
      TextDirection.ltr,
    );
    // The play button sits at the start of the row, on the right.
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(
      tester.getCenter(find.byKey(const Key('mushaf-play'))).dx,
      greaterThan(width / 2),
    );
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('the list and the reader fit at 200% text size', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(db, now, client: SurahHttp().client),
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: const NurdayApp(),
        ),
      ),
    );
    await settle(tester);
    await go(tester, '/more/mushaf');
    expect(tester.takeException(), isNull);
    await go(tester, '/more/mushaf/1?ayah=3');
    expect(tester.takeException(), isNull);
    expect(find.text('[ fixture arabic 1:3 ]'), findsOneWidget);
    await close(tester, db);
  });
}
