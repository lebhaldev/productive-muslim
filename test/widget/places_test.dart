import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurday/app/app.dart';
import 'package:nurday/data/db/database.dart';
import 'package:nurday/features/places/mosques_screen.dart';

import '../helpers.dart';
import 'app_flow_test.dart' show settle, scrollTo;

void main() {
  final now = DateTime(2026, 10, 5, 7, 12);

  /// Overpass answers from [overpass]; everything else from the usual fakes.
  ({AppDatabase db, List<http.Request> asked, List<Uri> opened}) setUp0() =>
      (db: memoryDb(), asked: [], opened: []);

  Future<({AppDatabase db, List<http.Request> asked, List<Uri> opened})> pump(
    WidgetTester tester, {
    String? overpass,
    bool offline = false,
    bool savedCity = true,
    Located located = (lat: 51.5074, lon: -0.1278, failure: null),
    bool mapsApp = true,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final t = setUp0();
    if (savedCity) {
      await tester.runAsync(
        () => t.db.putSettings({
          'city': 'London',
          'lat': '51.5074',
          'lon': '-0.1278',
        }),
      );
    }
    final others = fakeHttp();
    final client = MockClient((req) async {
      if (req.url.host == 'overpass-api.de') {
        t.asked.add(req);
        if (offline) throw const SocketException('offline');
        return http.Response.bytes(
          (overpass ?? fixture('overpass_mosques.json')).codeUnits,
          200,
        );
      }
      return others.send(req).then(http.Response.fromStream);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...testOverrides(t.db, now, client: client),
          deviceLocatorProvider.overrideWithValue(() async => located),
          linkLauncherProvider.overrideWithValue((uri) async {
            t.opened.add(uri);
            return mapsApp || uri.scheme != 'geo';
          }),
        ],
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const NurdayApp(),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('tab-More')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('more-mosques')));
    await tester.tap(find.byKey(const Key('more-mosques')));
    await settle(tester);
    return t;
  }

  Future<void> done(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.runAsync(db.close);
  }

  testWidgets('saved city: lists mosques nearest first, opens in maps', (
    tester,
  ) async {
    final t = await pump(tester);
    expect(find.text('Mosques nearby'), findsOneWidget);
    // Nothing is fetched until the user asks.
    expect(t.asked, isEmpty);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mosques-saved-city')));
    await settle(tester);
    // Three within 5 km is fewer than five, so the search widened.
    expect(t.asked, hasLength(2));
    expect(t.asked.first.headers['User-Agent'], 'Nurday/1.2 (Android app)');
    expect(find.textContaining('3 within 15 km of '), findsOneWidget);
    expect(find.textContaining('of your location'), findsNothing);
    expect(find.text('Mosque'), findsOneWidget); // the unnamed one
    expect(find.text('Fixture Mosque Near'), findsOneWidget);
    expect(find.text('No centre, skipped'), findsNothing);
    final unnamed = tester.getTopLeft(find.text('Mosque')).dy;
    final near = tester.getTopLeft(find.text('Fixture Mosque Near')).dy;
    final far = tester.getTopLeft(find.text('Fixture Mosque Far')).dy;
    expect(unnamed < near && near < far, isTrue);
    expect(find.text('4.2 km'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('mosque-node-1003')));
    await tester.tap(find.byKey(const Key('mosque-node-1003')));
    await settle(tester);
    expect(t.opened.single.scheme, 'geo');
    expect(t.opened.single.toString(), contains('(Fixture%20Mosque%20Near)'));

    await scrollTo(tester, find.byKey(const Key('osm-attribution')));
    await tester.tap(find.byKey(const Key('osm-attribution')));
    await settle(tester);
    expect(t.opened.last.toString(), 'https://www.openstreetmap.org/copyright');
    expect(find.textContaining('Open Database License (ODbL)'), findsOneWidget);
    await done(tester, t.db);
  });

  testWidgets('no maps app: falls back to openstreetmap.org', (tester) async {
    final t = await pump(tester, mapsApp: false);
    await tester.tap(find.byKey(const Key('mosques-saved-city')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('mosque-way-2002')));
    await tester.tap(find.byKey(const Key('mosque-way-2002')));
    await settle(tester);
    expect(t.opened.map((u) => u.scheme), ['geo', 'https']);
    expect(t.opened.last.toString(), 'https://www.openstreetmap.org/way/2002');
    await done(tester, t.db);
  });

  testWidgets('near me uses the position, and the result stays this session', (
    tester,
  ) async {
    final t = await pump(
      tester,
      savedCity: false,
      located: (lat: 51.5074, lon: -0.1278, failure: null),
    );
    expect(find.byKey(const Key('mosques-saved-city')), findsNothing);
    expect(find.byKey(const Key('mosques-set-city')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mosques-near-me')));
    await settle(tester);
    expect(find.text('3 within 15 km of your location'), findsOneWidget);
    expect(t.asked, hasLength(2));
    expect(t.asked.first.bodyFields['data'], contains('51.507,-0.128'));

    await tester.tap(find.byKey(const Key('tab-More')));
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('more-mosques')));
    await tester.tap(find.byKey(const Key('more-mosques')));
    await settle(tester);
    expect(find.text('3 within 15 km of your location'), findsOneWidget);
    expect(t.asked, hasLength(2));
    await done(tester, t.db);
  });

  testWidgets('permission refused: says so and fetches nothing', (
    tester,
  ) async {
    final t = await pump(
      tester,
      located: (lat: 0, lon: 0, failure: LocateFailure.denied),
    );
    await tester.tap(find.byKey(const Key('mosques-near-me')));
    await settle(tester);
    expect(
      find.textContaining('Location permission was not granted'),
      findsOneWidget,
    );
    expect(t.asked, isEmpty);
    await done(tester, t.db);
  });

  testWidgets('offline and empty states', (tester) async {
    var t = await pump(tester, offline: true);
    await tester.tap(find.byKey(const Key('mosques-saved-city')));
    await settle(tester);
    expect(find.textContaining('You seem to be offline'), findsOneWidget);
    await done(tester, t.db);

    t = await pump(tester, overpass: '{"elements": []}');
    await tester.tap(find.byKey(const Key('mosques-saved-city')));
    await settle(tester);
    expect(find.byKey(const Key('mosques-empty')), findsOneWidget);
    expect(find.text('No mosques found'), findsOneWidget);
    expect(find.textContaining('within 15 km'), findsOneWidget);
    await done(tester, t.db);
  });

  testWidgets('mosques screen fits at 200% text size', (tester) async {
    final t = await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    await scrollTo(tester, find.byKey(const Key('mosques-saved-city')));
    await tester.tap(find.byKey(const Key('mosques-saved-city')));
    await settle(tester);
    expect(tester.takeException(), isNull);
    await scrollTo(tester, find.byKey(const Key('osm-attribution')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(tester.takeException(), isNull);
    await tester.runAsync(t.db.close);
  });
}
