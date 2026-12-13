import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:nurday/app/providers.dart';
import 'package:nurday/core/day_key.dart';
import 'package:nurday/data/content/daily_content_service.dart';
import 'package:nurday/data/content/quran_client.dart';
import 'package:nurday/data/content/recitation.dart';
import 'package:nurday/data/db/database.dart';
import 'package:nurday/data/reminders.dart';
import 'package:nurday/data/weather/weather.dart';
import 'package:nurday/features/fasting/fasting_screen.dart';
import 'package:nurday/features/quran/quran_reading_screen.dart';

import 'helpers.dart';

/// An audio player whose sources never load, as when the phone is offline.
class _OfflineAudio extends Fake implements AudioPlayer {
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<int?> get currentIndexStream => const Stream.empty();
  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async => throw PlayerException(0, 'offline', 0);
}

void main() {
  final now = DateTime(2026, 10, 5, 7, 12);

  group('prayer alerts', () {
    test('one-off reminders already past are not scheduled', () {
      final plan = [
        const Reminder(id: 0, time: '06:00', title: 'Daily', body: ''),
        Reminder(
          id: 2000,
          time: '05:40',
          title: 'Fajr',
          body: '',
          at: DateTime(2026, 10, 5, 5, 40),
        ),
        Reminder(
          id: 2001,
          time: '12:50',
          title: 'Dhuhr',
          body: '',
          at: DateTime(2026, 10, 5, 12, 50),
        ),
      ];
      expect(upcomingReminders(plan, now).map((r) => r.id), [0, 2001]);
    });

    test('overlapping syncs run one at a time, and only the latest '
        'waiting plan is applied', () async {
      final applied = <int>[];
      var running = 0, most = 0;
      final first = Completer<void>();
      final q = LatestOnlyQueue<int>((v) async {
        running++;
        if (running > most) most = running;
        applied.add(v);
        if (v == 1) await first.future;
        running--;
      });
      final a = q.add(1), b = q.add(2), c = q.add(3);
      first.complete();
      await Future.wait([a, b, c]);
      expect(applied, [1, 3]);
      expect(most, 1);

      // A failed sync is reported and the next one still runs.
      final failing = LatestOnlyQueue<int>((v) async {
        if (v == 1) throw StateError('boom');
        applied.add(v);
      });
      await expectLater(failing.add(1), throwsStateError);
      await failing.add(4);
      expect(applied.last, 4);
    });

    test('the plan covers two weeks of prayers, none in the past', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await db.putSettings({
        'prayerAlerts': 'true',
        'lat': '51.51',
        'lon': '-0.13',
        'placeName': 'London',
      });
      final c = ProviderContainer(overrides: testOverrides(db, now));
      addTearDown(c.dispose);
      c.listen(reminderPlanProvider, (_, _) {});
      await c.read(settingsProvider.future);
      await c.read(habitsProvider.future);
      final plan = c.read(reminderPlanProvider)!;
      final prayers = [for (final r in plan) ?r.at];
      expect(prayers, isNotEmpty);
      expect(prayers.every((t) => t.isAfter(now)), isTrue);
      expect(
        prayers.last.difference(now).inDays,
        greaterThanOrEqualTo(13),
        reason: 'alerts keep coming for two weeks without opening Nurday',
      );
      // The fake scheduler refuses past times, like the plugin.
      await c.read(reminderSchedulerProvider).sync(plan);
    });
  });

  group('day and minute ticks', () {
    testWidgets('the day changes at the minute boundary and on resume', (
      tester,
    ) async {
      final clock = MutableClock(DateTime(2026, 10, 5, 23, 59, 30));
      final c = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(clock)],
      );
      final days = <String>[];
      c.listen(todayProvider, (_, next) {
        if (next.hasValue) days.add(next.value!);
      }, fireImmediately: true);
      await tester.pump();
      expect(days.last, '2026-10-05');

      clock.time = DateTime(2026, 10, 6, 0, 0, 0, 100);
      await tester.pump(const Duration(seconds: 31));
      expect(days.last, '2026-10-06', reason: 'not up to a minute late');

      // The phone slept through the next midnight with timers paused.
      clock.time = DateTime(2026, 10, 7, 8);
      c.read(appResumedProvider.notifier).resumed();
      await tester.pump();
      expect(days.last, '2026-10-07');
      c.dispose();
    });

    testWidgets('the minute ticks on the boundary and on resume', (
      tester,
    ) async {
      final clock = MutableClock(DateTime(2026, 10, 5, 10, 0, 40));
      final c = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(clock)],
      );
      final ticks = <DateTime>[];
      c.listen(minuteProvider, (_, next) {
        if (next.hasValue) ticks.add(next.value!);
      }, fireImmediately: true);
      await tester.pump();
      expect(ticks, hasLength(1));
      clock.time = DateTime(2026, 10, 5, 10, 1, 0, 100);
      await tester.pump(const Duration(seconds: 21));
      expect(ticks, hasLength(2));
      clock.time = DateTime(2026, 10, 5, 12, 30, 5);
      c.read(appResumedProvider.notifier).resumed();
      await tester.pump();
      expect(ticks.last, clock.time);
      c.dispose();
    });
  });

  group('weather', () {
    late AppDatabase db;
    setUp(() => db = memoryDb());
    tearDown(() => db.close());

    Future<void> cache(String place, double lat, double lon, DateTime at) =>
        db.putWeather(
          place,
          jsonEncode(
            Weather(
              nowC: 20,
              hiC: 22,
              loC: 12,
              code: 0,
              place: place,
              lat: lat,
              lon: lon,
            ).toJson(),
          ),
          at,
        );

    test(
      'a snapshot under 30 minutes old is shown without a request',
      () async {
        var requests = 0;
        final client = MockClient((req) async {
          requests++;
          return http.Response(fixture('open_meteo_forecast.json'), 200);
        });
        await cache(
          'London',
          51.51,
          -0.13,
          now.subtract(const Duration(minutes: 10)),
        );
        final w = await WeatherService(
          client,
          db,
          () => now,
        ).load(lat: 51.51, lon: -0.13, placeName: 'London');
        expect(requests, 0);
        expect(w.weather!.nowC, 20);

        await cache(
          'London',
          51.51,
          -0.13,
          now.subtract(const Duration(hours: 1)),
        );
        await WeatherService(
          client,
          db,
          () => now,
        ).load(lat: 51.51, lon: -0.13, placeName: 'London');
        expect(requests, 1, reason: 'an hour-old snapshot is refreshed');
      },
    );

    test('a snapshot for another place is never shown', () async {
      await cache(
        'London',
        51.51,
        -0.13,
        now.subtract(const Duration(hours: 2)),
      );
      final offline = WeatherService(fakeHttp(online: false), db, () => now);
      final paris = await offline.load(
        lat: 48.86,
        lon: 2.35,
        placeName: 'Paris',
      );
      expect(paris.weather, isNull);
      expect(paris.error, isNotNull);
      final typed = await offline.load(city: 'Paris');
      expect(typed.weather, isNull);
      // The same place still falls back to its last snapshot offline.
      final london = await offline.load(
        lat: 51.51,
        lon: -0.13,
        placeName: 'London',
      );
      expect(london.weather!.place, 'London');
    });

    test(
      'unrelated settings do not reload the weather or the daily content',
      () async {
        await db.putSettings({'city': 'London'});
        final c = ProviderContainer(overrides: testOverrides(db, now));
        addTearDown(c.dispose);
        var weather = 0, content = 0;
        c.listen(weatherProvider, (_, _) => weather++);
        c.listen(dailyContentProvider, (_, _) => content++);
        await c.read(weatherProvider.future);
        await c.read(dailyContentProvider.future);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        weather = 0;
        content = 0;
        await db.putSetting('unit', 'F');
        await db.putSetting('motion', 'reduced');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(weather, 0);
        expect(content, 0);
      },
    );
  });

  group('ayah source replies', () {
    for (final (name, body) in [
      ('not JSON', '<html>Service unavailable</html>'),
      ('JSON of another shape', '{"data": []}'),
    ]) {
      test(
        'a 200 reply that is $name is reported as the source failing',
        () async {
          final client = QuranClient(
            MockClient((_) async => http.Response(body, 200)),
          );
          await expectLater(
            client.fetch('2:255', Translation.sahih),
            throwsA(isA<ContentSourceException>()),
          );
          final db = memoryDb();
          addTearDown(db.close);
          final c = await DailyContentService(
            db: db,
            quran: client,
            loadAsset: fixtureAssets,
            now: () => now,
          ).load('2026-10-05', Translation.sahih);
          expect(c.ayah.value, isNull);
          expect(c.ayah.error, contains('AlQuran Cloud'));
          expect(c.hadith.value, isNotNull);
          expect(c.quote.value, isNotNull);
        },
      );
    }

    test(
      'a slow ayah source does not hold back the hadith and quote',
      () async {
        final reply = Completer<http.Response>();
        final db = memoryDb();
        addTearDown(db.close);
        final service = DailyContentService(
          db: db,
          quran: QuranClient(MockClient((_) => reply.future)),
          loadAsset: (path) async {
            // The ayah list is read first; the bundled files must not wait
            // for the network.
            if (!path.contains('ayah_refs')) {
              expect(reply.isCompleted, isFalse);
            }
            return fixtureAssets(path);
          },
          now: () => now,
        );
        final loading = service.load('2026-10-05', Translation.sahih);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        reply.complete(http.Response('x', 500));
        final c = await loading;
        expect(c.hadith.value, isNotNull);
      },
    );
  });

  group('make-up fasts', () {
    late AppDatabase db;
    setUp(() => db = memoryDb());
    tearDown(() => db.close());
    Future<String?> owed() async =>
        (await db.watchSettings().first)['qadaFasts'];

    test('logging and un-logging at zero leaves the count at zero', () async {
      await db.putSetting('qadaFasts', '0');
      await logFast(db, '2026-10-05', 'makeup', now);
      await logFast(db, '2026-10-05', null, now);
      expect(await owed(), '0');
      await logFast(db, '2026-10-05', 'makeup', now);
      await logFast(db, '2026-10-05', 'fast', now);
      expect(await owed(), '0');
    });

    test('un-logging puts back only what logging took', () async {
      await db.putSetting('qadaFasts', '2');
      await logFast(db, '2026-10-05', 'makeup', now);
      expect(await owed(), '1');
      await logFast(db, '2026-10-05', 'makeup', now);
      expect(await owed(), '1', reason: 'logging twice takes one');
      await logFast(db, '2026-10-05', null, now);
      expect(await owed(), '2');
      await logFast(db, '2026-10-05', null, now);
      expect(await owed(), '2');
    });
  });

  test('a recitation that cannot start goes back to idle', () async {
    final player = JustAudioPlayer(_OfflineAudio());
    final states = <PlaybackState>[];
    final sub = player.states.listen(states.add);
    await expectLater(
      player.play('surah:1', ['https://example.invalid/1.mp3']),
      throwsA(isA<PlayerException>()),
    );
    await Future<void>.delayed(Duration.zero);
    expect(player.state, idlePlayback);
    expect(states.last, idlePlayback);
    await sub.cancel();
  });

  test('the finish-date picker opens inside its range', () {
    String start(String? goal) => dayKey(goalPickerStart('2026-10-05', goal));
    expect(start('2026-09-01'), '2026-10-05', reason: 'a passed goal');
    expect(start('2026-11-01'), '2026-11-01');
    expect(start('2030-01-01'), '2028-10-04');
    expect(start(null), '2026-11-04');
  });

  test('several settings are written together', () async {
    final db = memoryDb();
    addTearDown(db.close);
    await db.putSettings({'city': 'Rabat', 'lat': '34.02', 'lon': '-6.84'});
    final s = await db.watchSettings().first;
    expect([s['city'], s['lat'], s['lon']], ['Rabat', '34.02', '-6.84']);
  });
}
