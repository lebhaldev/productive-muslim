import 'dart:convert';

import 'package:home_widget/home_widget.dart';

import '../l10n/strings.dart';
import 'prayer/prayer.dart';

/// Writes what the home-screen widgets show; faked in tests.
abstract interface class HomeWidgetSink {
  Future<void> write(Map<String, String> data);

  /// Links a widget opened Nurday with (`nurday://habits`), first the one
  /// that started the app, then any while it runs.
  Stream<Uri> launches();
}

/// The Android widget providers (see android/app/src/main/kotlin).
const homeWidgetProviders = [
  'com.nurday.app.NextPrayerWidget',
  'com.nurday.app.HabitsWidget',
  'com.nurday.app.RamadanWidget',
];

class AndroidHomeWidget implements HomeWidgetSink {
  @override
  Future<void> write(Map<String, String> data) async {
    try {
      for (final e in data.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
    } catch (_) {
      // No widget support here (tests, desktop): nothing to update.
      return;
    }
    final times = widgetUpdateTimes(data);
    for (final name in homeWidgetProviders) {
      try {
        await HomeWidget.updateWidget(qualifiedAndroidName: name);
        // Redraw at each prayer time and at midnight, so the widgets move
        // on without Nurday being opened.
        await HomeWidget.scheduleWidgetUpdates(
          times,
          qualifiedAndroidName: name,
        );
      } catch (_) {
        // One widget failing must not stop the others.
      }
    }
  }

  @override
  Stream<Uri> launches() async* {
    try {
      final first = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (first != null) yield first;
    } catch (_) {
      return;
    }
    yield* HomeWidget.widgetClicked
        .where((u) => u != null)
        .cast<Uri>()
        .handleError((Object _) {});
  }
}

/// The route a widget link opens, or null for the app's usual start.
String? routeForWidgetLink(Uri uri) =>
    uri.scheme == 'nurday' && uri.host == 'habits' ? '/habits' : null;

/// One step of the Ramadan widget's countdown: its header ("Iftar in"), the
/// prayer it falls on and when.
typedef CountdownEvent = ({String header, String name, DateTime at});

/// In Ramadan the countdown is to suhoor's end (Fajr) and iftar (Maghrib);
/// on other days to each of the five prayers.
List<CountdownEvent> countdownEvents(
  List<({PrayerDay day, bool ramadan})> days,
) => [
  for (final d in days)
    if (d.ramadan) ...[
      (
        header: tr('Suhoor ends in'),
        name: prayerLabels[PrayerName.fajr]!,
        at: d.day[PrayerName.fajr],
      ),
      (
        header: tr('Iftar in'),
        name: prayerLabels[PrayerName.maghrib]!,
        at: d.day[PrayerName.maghrib],
      ),
    ] else
      for (final p in fivePrayers)
        (header: tr('Next prayer'), name: prayerLabels[p]!, at: d.day[p]),
];

/// The widgets' data: prayer names (already in the interface language)
/// with their times as epoch milliseconds, today then tomorrow; today's
/// habit count (valid until [habitsUntil], then [habitsReset]); and the
/// Ramadan widget's countdown steps.
Map<String, String> widgetData({
  required List<({String name, DateTime at})> times,
  required String title,
  required String empty,
  required String place,
  String habitsTitle = '',
  String habitsCount = '',
  String habitsReset = '',
  DateTime? habitsUntil,
  List<CountdownEvent> events = const [],
}) => {
  'np_times': jsonEncode([
    for (final t in times) {'n': t.name, 't': t.at.millisecondsSinceEpoch},
  ]),
  'np_title': title,
  'np_empty': empty,
  'np_place': place,
  'hb_title': habitsTitle,
  'hb_count': habitsCount,
  'hb_reset': habitsReset,
  'hb_until': '${habitsUntil?.millisecondsSinceEpoch ?? 0}',
  'rd_events': jsonEncode([
    for (final e in events)
      {'h': e.header, 'n': e.name, 't': e.at.millisecondsSinceEpoch},
  ]),
};

/// When the widgets should redraw: every prayer and countdown time, and
/// midnight (the habit count starts again).
List<DateTime> widgetUpdateTimes(Map<String, String> data) {
  final ms = <int>{};
  for (final key in ['np_times', 'rd_events']) {
    try {
      for (final o in jsonDecode(data[key] ?? '[]') as List) {
        ms.add((o as Map)['t'] as int);
      }
    } catch (_) {}
  }
  final until = int.tryParse(data['hb_until'] ?? '') ?? 0;
  if (until > 0) ms.add(until);
  return [
    for (final t in ms.toList()..sort()) DateTime.fromMillisecondsSinceEpoch(t),
  ];
}
