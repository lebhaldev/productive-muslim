import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' show Geocoding;
import 'package:http/http.dart' as http;

import '../core/clock.dart';
import '../core/practice.dart';
import '../core/day_key.dart';
import '../data/app_lock.dart';
import '../data/battery.dart';
import '../data/backup_files.dart';
import '../data/compass.dart';
import '../data/home_widget_sync.dart';
import '../data/content/content_models.dart';
import '../data/content/daily_content_service.dart';
import '../data/content/quran_client.dart';
import '../data/content/recitation.dart';
import '../data/db/database.dart';
import '../data/drive_backup.dart';
import '../data/prayer/prayer.dart';
import '../data/reminders.dart';
import '../data/weather/weather.dart';
import '../l10n/strings.dart';
import 'app_settings.dart';

export 'app_settings.dart';

final clockProvider = Provider<Clock>((ref) => const Clock());

/// Overridden in main() and in tests.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError(),
);

final httpClientProvider = Provider<http.Client>((ref) => http.Client());

final backupFilesProvider = Provider<BackupFiles>((ref) => const BackupFiles());

final googleAuthProvider = Provider<GoogleAuth>((ref) => GoogleSignInAuth());

final driveSyncProvider = Provider<DriveSync>(
  (ref) => DriveSync(
    db: ref.watch(databaseProvider),
    auth: ref.watch(googleAuthProvider),
    drive: DriveBackup(ref.watch(httpClientProvider)),
    now: ref.watch(clockProvider).now,
  ),
);

/// Whether a fresh install opens on the first-run steps (off in tests that
/// don't exercise them).
final firstRunEnabledProvider = Provider<bool>((ref) => true);

final appLockProvider = Provider<AppLock>((ref) => AppLock());

/// True once the user has unlocked the journal; cleared when the app goes to
/// the background.
class JournalUnlocked extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final journalUnlockedProvider = NotifierProvider<JournalUnlocked, bool>(
  JournalUnlocked.new,
);

/// Whether journal text must be hidden right now.
final journalLockedProvider = Provider<bool>(
  (ref) =>
      (ref.watch(settingsProvider).value?.journalLock ?? false) &&
      !ref.watch(journalUnlockedProvider),
);

final assetLoaderProvider = Provider<AssetLoader>((ref) => rootBundleLoader);

/// Bumped each time the app comes back to the screen, so the day and the
/// minute are re-checked at once instead of at the next tick (a phone can
/// sleep through midnight with the timers paused).
class AppResumes extends Notifier<int> {
  @override
  int build() => 0;
  void resumed() => state++;
}

final appResumedProvider = NotifierProvider<AppResumes, int>(AppResumes.new);

/// Calls [tick] just after every minute boundary of [clock], so a countdown
/// or the day changes when the clock's minute does, not up to a minute late.
class MinuteTicker {
  MinuteTicker(this.clock, this.tick) {
    restart();
  }
  final Clock clock;
  final void Function() tick;
  Timer? _timer;

  /// Re-aligns to the next boundary (after a resume the old timer may be off).
  void restart() {
    _timer?.cancel();
    final now = clock.now();
    final next = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    var wait = next.difference(now);
    if (wait <= Duration.zero || wait > const Duration(minutes: 1)) {
      wait = const Duration(minutes: 1);
    }
    _timer = Timer(wait + const Duration(milliseconds: 50), () {
      tick();
      restart();
    });
  }

  void cancel() => _timer?.cancel();
}

/// Today's local day key; re-checked at every minute boundary and on resume
/// so content rolls over at local midnight (FR-2).
final todayProvider = StreamProvider<String>((ref) {
  final clock = ref.watch(clockProvider);
  final controller = StreamController<String>();
  var last = dayKey(clock.now());
  controller.add(last);
  void check() {
    final k = dayKey(clock.now());
    if (k != last) {
      last = k;
      controller.add(k);
    }
  }

  final ticker = MinuteTicker(clock, check);
  ref.listen(appResumedProvider, (_, _) {
    check();
    ticker.restart();
  });
  ref.onDispose(() {
    ticker.cancel();
    controller.close();
  });
  return controller.stream;
});

String todayKey(Ref ref) =>
    ref.watch(todayProvider).value ?? dayKey(ref.read(clockProvider).now());

final habitsProvider = StreamProvider<List<Habit>>(
  (ref) => ref.watch(databaseProvider).watchHabits(),
);

/// habitId → set of day keys with a completion.
final completionsProvider = StreamProvider<Map<int, Set<String>>>(
  (ref) => ref.watch(databaseProvider).watchCompletions().map((rows) {
    final m = <int, Set<String>>{};
    for (final r in rows) {
      (m[r.habitId] ??= <String>{}).add(r.dayKey);
    }
    return m;
  }),
);

final activitiesProvider = StreamProvider<List<Activity>>(
  (ref) => ref.watch(databaseProvider).watchActivities(),
);

/// dayKey → mood value 0..4
final moodsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref
      .watch(databaseProvider)
      .watchMoods()
      .map((rows) => {for (final r in rows) r.dayKey: r.value}),
);

/// dayKey → names of the prayers logged that day (FR-16).
final prayerLogsProvider = StreamProvider<Map<String, Set<String>>>(
  (ref) => ref.watch(databaseProvider).watchPrayerLogs().map((rows) {
    final m = <String, Set<String>>{};
    for (final r in rows) {
      (m[r.dayKey] ??= <String>{}).add(r.prayer);
    }
    return m;
  }),
);

/// Day keys marked excused (FR-18).
final excusedDaysProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(databaseProvider).watchExcusedDays(),
);

final duasProvider = StreamProvider<List<Dua>>(
  (ref) => ref.watch(databaseProvider).watchDuas(),
);

final journalsProvider = StreamProvider<Map<String, Journal>>(
  (ref) => ref
      .watch(databaseProvider)
      .watchJournals()
      .map((rows) => {for (final r in rows) r.dayKey: r}),
);

final settingsProvider = StreamProvider<AppSettings>(
  (ref) => ref.watch(databaseProvider).watchSettings().map(AppSettings.new),
);

AppSettings settingsOf(WidgetRef ref) =>
    ref.watch(settingsProvider).value ?? const AppSettings({});

final contentServiceProvider = Provider<DailyContentService>(
  (ref) => DailyContentService(
    db: ref.watch(databaseProvider),
    quran: QuranClient(ref.watch(httpClientProvider)),
    loadAsset: ref.watch(assetLoaderProvider),
    now: ref.watch(clockProvider).now,
  ),
);

/// How many times the user tapped "Show another" per card, for one day.
class ContentOffsets extends Notifier<({String day, Map<String, int> n})> {
  @override
  ({String day, Map<String, int> n}) build() => (day: '', n: const {});

  void next(String day, String kind) {
    final n = state.day == day ? {...state.n} : <String, int>{};
    n[kind] = (n[kind] ?? 0) + 1;
    state = (day: day, n: n);
  }
}

final contentOffsetsProvider =
    NotifierProvider<ContentOffsets, ({String day, Map<String, int> n})>(
      ContentOffsets.new,
    );

final dailyContentProvider = FutureProvider<DailyContent>((ref) async {
  final day = todayKey(ref);
  // Only the translation matters here; other settings must not reload it.
  final translation = await ref.watch(
    settingsProvider.selectAsync((s) => s.translation),
  );
  final offsets = ref.watch(contentOffsetsProvider);
  return ref
      .watch(contentServiceProvider)
      .load(
        day,
        translation,
        offsets: offsets.day == day ? offsets.n : const {},
      );
});

/// The bundled hadith dataset by id, read verbatim (Saved, FR-17 card).
final hadithByIdProvider = FutureProvider<Map<String, Hadith>>((ref) async {
  final raw = await ref.watch(assetLoaderProvider)(
    DailyContentService.hadithAsset,
  );
  return {
    for (final j
        in ((jsonDecode(raw) as Map)['hadiths'] as List)
            .cast<Map<String, dynamic>>())
      j['id'] as String: Hadith.fromJson(j),
  };
});

final compassProvider = Provider<Compass>((ref) => SensorCompass());

final homeWidgetProvider = Provider<HomeWidgetSink>(
  (ref) => AndroidHomeWidget(),
);

/// What the next-prayer home-screen widget should show, or null without a
/// location. Recomputed when the day, place, settings or language change.
final homeWidgetDataProvider = Provider<Map<String, String>>((ref) {
  ref.watch(settingsProvider.select((s) => s.value?.language));
  final today = todayKey(ref);
  final loc = ref.watch(prayerLocationProvider);
  final day = ref.watch(prayerDayProvider(today));
  final tomorrow = ref.watch(prayerDayProvider(shiftDay(today, 1)));
  final offset =
      ref.watch(settingsProvider.select((s) => s.value?.hijriOffset)) ?? 0;
  // Today's habits, the same count as the bar on Today.
  final habits = (ref.watch(habitsProvider).value ?? const <Habit>[]).where(
    (h) => !h.archived,
  );
  final done = ref.watch(completionsProvider).value ?? const {};
  final total = habits.length;
  final n = habits.where((h) => done[h.id]?.contains(today) ?? false).length;
  final date = parseDayKey(today);
  return widgetData(
    times: [
      if (day != null && tomorrow != null)
        for (final d in [day, tomorrow])
          for (final p in fivePrayers) (name: prayerLabels[p]!, at: d[p]),
    ],
    title: tr('Next prayer'),
    empty: tr('Open Nurday to set your city'),
    place: loc?.place ?? '',
    habitsTitle: tr("Today's habits"),
    habitsCount: total == 0
        ? tr('No habits yet')
        : tr('{0} of {1} habits done today', [n, total]),
    habitsReset: total == 0
        ? tr('No habits yet')
        : tr('{0} of {1} habits done today', [0, total]),
    habitsUntil: DateTime(date.year, date.month, date.day + 1),
    events: countdownEvents([
      if (day != null && tomorrow != null)
        for (final (i, d) in [day, tomorrow].indexed)
          (
            day: d,
            ramadan:
                hijriDate(
                  DateTime(date.year, date.month, date.day + i),
                  offset: offset,
                ).month ==
                9,
          ),
    ]),
  );
});

/// Live magnetic heading while a screen listens.
final headingProvider = StreamProvider.autoDispose<double>(
  (ref) => ref.watch(compassProvider).headings(),
);

/// Magnetic declination at the prayer location, degrees east.
final declinationProvider = FutureProvider.autoDispose<double>((ref) async {
  final loc = ref.watch(prayerLocationProvider);
  if (loc == null) return 0;
  return ref.watch(compassProvider).declination(loc.lat, loc.lon);
});

final recitationClientProvider = Provider<RecitationClient>(
  (ref) => RecitationClient(ref.watch(httpClientProvider)),
);

final recitationPlayerProvider = Provider<RecitationPlayer>(
  (ref) => JustAudioPlayer(),
);

/// What the recitation player is doing now.
final playbackProvider = StreamProvider<PlaybackState>((ref) async* {
  final player = ref.watch(recitationPlayerProvider);
  yield player.state;
  yield* player.states;
});

/// Loads a list once from AlQuran Cloud and keeps it on the phone (in the
/// content cache under day `static`), so it works offline afterwards.
Future<List<T>> _cachedList<T>(
  Ref ref,
  String kind,
  Future<List<T>> Function() fetch,
  Object? Function(T) encode,
  T Function(Map) decode,
) async {
  final db = ref.read(databaseProvider);
  final cached = await db.cachedContent('static', kind);
  final now = ref.read(clockProvider).now();
  if (cached != null && now.difference(cached.fetchedAt).inDays < 30) {
    return [for (final m in jsonDecode(cached.payload) as List) decode(m)];
  }
  try {
    final fresh = await fetch();
    await db.putContent(
      'static',
      kind,
      jsonEncode([for (final x in fresh) encode(x)]),
      now,
    );
    return fresh;
  } on ContentSourceException {
    if (cached != null) {
      return [for (final m in jsonDecode(cached.payload) as List) decode(m)];
    }
    rethrow;
  }
}

/// Arabic verse-by-verse reciters available for playback.
final recitersProvider = FutureProvider<List<Reciter>>(
  (ref) => _cachedList<Reciter>(
    ref,
    'reciters',
    () => ref.read(recitationClientProvider).reciters(),
    (r) => {'id': r.id, 'name': r.name, 'englishName': r.englishName},
    (m) => (
      id: m['id'] as String,
      name: m['name'] as String,
      englishName: m['englishName'] as String,
    ),
  ),
);

/// The 114 surahs with their names and ayah counts.
final surahsProvider = FutureProvider<List<SurahInfo>>(
  (ref) => _cachedList<SurahInfo>(
    ref,
    'surahs',
    () => ref.read(recitationClientProvider).surahs(),
    (x) => {
      'number': x.number,
      'name': x.name,
      'englishName': x.englishName,
      'ayahs': x.ayahs,
    },
    (m) => (
      number: m['number'] as int,
      name: m['name'] as String,
      englishName: m['englishName'] as String,
      ayahs: m['ayahs'] as int,
    ),
  ),
);

/// Pages of Qur'an read per day.
final quranReadsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(databaseProvider).watchQuranReads(),
);

/// Fasts kept per day: `fast` or `makeup`.
final fastsProvider = StreamProvider<Map<String, String>>(
  (ref) => ref.watch(databaseProvider).watchFasts(),
);

/// Today's tasbih counts per phrase id.
final dhikrTodayProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(databaseProvider).watchDhikr(todayKey(ref)),
);

typedef DhikrPhrase = ({
  String id,
  String arabic,
  String translit,
  String? hadith,
});

/// Tasbih phrases from `assets/content/dhikr.json` (Arabic stays in assets).
final dhikrPhrasesProvider = FutureProvider<List<DhikrPhrase>>((ref) async {
  final raw = await ref.watch(assetLoaderProvider)('assets/content/dhikr.json');
  return [
    for (final p in ((jsonDecode(raw) as Map)['phrases'] as List).cast<Map>())
      (
        id: p['id'] as String,
        arabic: p['arabic'] as String,
        translit: p['translit'] as String,
        hadith: p['hadith'] as String?,
      ),
  ];
});

/// Bukhari 6465 for the one-time card on Habits (FR-17); null if the
/// dataset lacks it.
final consistencyHadithProvider = FutureProvider<Hadith?>(
  (ref) async => (await ref.watch(hadithByIdProvider.future))['bukhari:6465'],
);

final bookmarksProvider = StreamProvider<List<Bookmark>>(
  (ref) => ref.watch(databaseProvider).watchBookmarks(),
);

final tafsirProvider = FutureProvider.family<Tafsir?, String>(
  (ref, ayahRef) => ref.watch(contentServiceProvider).tafsirFor(ayahRef),
);

final weatherServiceProvider = Provider<WeatherService>(
  (ref) => WeatherService(
    ref.watch(httpClientProvider),
    ref.watch(databaseProvider),
    ref.watch(clockProvider).now,
  ),
);

/// Turns coordinates into a place name with the phone's own geocoder;
/// faked in tests.
typedef ReverseGeocoder =
    Future<({String? name, String? countryCode})> Function(
      double lat,
      double lon,
    );

final reverseGeocoderProvider = Provider<ReverseGeocoder>(
  (ref) => (lat, lon) async {
    final marks = await Geocoding().placemarkFromCoordinates(lat, lon);
    if (marks.isEmpty) return (name: null, countryCode: null);
    final m = marks.first;
    String? pick(List<String?> xs) => xs.firstWhere(
      (x) => x != null && x.trim().isNotEmpty,
      orElse: () => null,
    );
    return (
      name: pick([m.locality, m.subAdministrativeArea, m.administrativeArea]),
      countryCode: m.isoCountryCode,
    );
  },
);

final weatherProvider = FutureProvider<WeatherState>((ref) async {
  todayKey(ref);
  // Only the place matters here; other settings must not refetch weather.
  final s = await ref.watch(
    settingsProvider.selectAsync(
      (s) => (
        city: s.city,
        lat: s.lat,
        lon: s.lon,
        placeName: s.placeName,
        countryCode: s.countryCode,
      ),
    ),
  );
  // Saved before place names existed: name "Use my location" once.
  if (s.lat != null && s.lon != null && s.placeName == null) {
    try {
      final p = await ref.read(reverseGeocoderProvider)(s.lat!, s.lon!);
      if (p.name != null) {
        final db = ref.read(databaseProvider);
        await db.putSetting('placeName', p.name!);
        if (p.countryCode != null) {
          await db.putSetting('countryCode', p.countryCode!);
        }
      }
    } catch (_) {
      // No geocoder: keep "My location".
    }
  }
  return ref
      .watch(weatherServiceProvider)
      .load(
        city: s.city,
        lat: s.lat,
        lon: s.lon,
        placeName: s.placeName,
        countryCode: s.countryCode,
      );
});

/// The day shown by Calendar and Journal (shared, as in the design).
class SelectedDay extends Notifier<String> {
  @override
  String build() => dayKey(ref.read(clockProvider).now());

  void set(String day) => state = day;
}

final selectedDayProvider = NotifierProvider<SelectedDay, String>(
  SelectedDay.new,
);

/// The activity being edited in the Activities form, if any.
class EditingActivity extends Notifier<Activity?> {
  @override
  Activity? build() => null;

  void set(Activity? a) => state = a;
}

final editingActivityProvider = NotifierProvider<EditingActivity, Activity?>(
  EditingActivity.new,
);

/// Today's day key for widgets.
String watchToday(WidgetRef ref) =>
    ref.watch(todayProvider).value ?? dayKey(ref.read(clockProvider).now());

final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => LocalReminderScheduler(),
);

final batteryHelperProvider = Provider<BatteryHelper>(
  (ref) => AndroidBatteryHelper(),
);

/// Ticks at every minute boundary and on resume, for countdowns.
final minuteProvider = StreamProvider<DateTime>((ref) {
  final clock = ref.watch(clockProvider);
  final controller = StreamController<DateTime>();
  controller.add(clock.now());
  final ticker = MinuteTicker(clock, () => controller.add(clock.now()));
  ref.listen(appResumedProvider, (_, _) {
    controller.add(clock.now());
    ticker.restart();
  });
  ref.onDispose(() {
    ticker.cancel();
    controller.close();
  });
  return controller.stream;
});

/// Where prayer times and Qibla are computed: "Use my location" if set,
/// otherwise the weather city (FR-12). Null until a location is known.
final prayerLocationProvider =
    Provider<({double lat, double lon, String place})?>((ref) {
      final s = ref.watch(settingsProvider).value;
      if (s == null) return null;
      if (s.lat != null && s.lon != null) {
        return (lat: s.lat!, lon: s.lon!, place: s.placeName ?? 'My location');
      }
      final w = ref.watch(weatherProvider).value?.weather;
      if (w?.lat == null || w?.lon == null) return null;
      return (lat: w!.lat!, lon: w.lon!, place: w.place);
    });

/// The chosen method, or the usual one for the weather city's country.
final prayerMethodProvider = Provider<PrayerMethod>((ref) {
  final s = ref.watch(settingsProvider).value;
  final chosen = s?.chosenPrayerMethod;
  if (chosen != null) return chosen;
  final w = ref.watch(weatherProvider).value?.weather;
  return PrayerMethod.forCountry(s?.countryCode ?? w?.countryCode);
});

/// Prayer times for [day] (a day key) at the prayer location.
final prayerDayProvider = Provider.family<PrayerDay?, String>((ref, day) {
  final loc = ref.watch(prayerLocationProvider);
  final s = ref.watch(settingsProvider).value;
  if (loc == null || s == null) return null;
  return prayerDay(
    lat: loc.lat,
    lon: loc.lon,
    date: parseDayKey(day),
    method: ref.watch(prayerMethodProvider),
    madhab: s.madhab,
    highLatitude: s.highLatitude,
    adjust: s.prayerAdjustments,
  );
});

/// How many days of prayer alerts are scheduled ahead, so they keep coming
/// even if Nurday is not opened for a while.
const prayerAlertDays = 14;

/// Reminders implied by the current settings and habits. Invalidated on
/// resume so prayer times that passed while away are dropped.
final reminderPlanProvider = Provider<List<Reminder>?>((ref) {
  final settings = ref.watch(settingsProvider).value;
  final habits = ref.watch(habitsProvider).value;
  if (settings == null || habits == null) return null;
  final today = todayKey(ref);
  final now = ref.read(clockProvider).now();
  final loc = ref.watch(prayerLocationProvider);
  final prayers =
      <({String name, DateTime at, String place, PrayerAlert alert})>[];
  if (settings.prayerAlerts && loc != null) {
    // One-off notifications for the next 14 days, rebuilt every day and on
    // resume. Times already past are left out: the plugin rejects them.
    for (var d = 0; d < prayerAlertDays; d++) {
      final times = ref.watch(prayerDayProvider(shiftDay(today, d)));
      if (times == null) break;
      for (final p in fivePrayers) {
        if (times[p].isAfter(now)) {
          prayers.add((
            name: prayerLabels[p]!,
            at: times[p],
            place: loc.place,
            alert: settings.prayerAlert(p),
          ));
        }
      }
    }
  }
  // Adhkar and the night check-in (practice.dart).
  final adhkar = {
    for (final slot in AdhkarSlot.values)
      slot: AdhkarReminder.parse(settings.raw[slot.reminderKey]),
  };
  final practiceDays = <PrayerDay>[];
  if (loc != null &&
      (settings.checkinReminder ||
          adhkar.values.any((r) => r is AfterPrayer))) {
    for (var d = 0; d < practiceReminderDays; d++) {
      final times = ref.watch(prayerDayProvider(shiftDay(today, d)));
      if (times == null) break;
      practiceDays.add(times);
    }
  }
  return planReminders(
    dailyTime: settings.dailyReminderOn ? settings.dailyReminder : null,
    practice: practiceReminders(
      adhkar: adhkar,
      checkin: settings.checkinReminder,
      days: practiceDays,
      now: now,
    ),
    habits: [
      for (final h in habits)
        (id: h.id, name: h.name, time: h.reminderTime, archived: h.archived),
    ],
    prayers: prayers,
    beforeMinutes: settings.prayerBefore,
  );
});
