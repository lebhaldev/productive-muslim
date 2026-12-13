import 'dart:convert';

import '../data/prayer/prayer.dart';
import '../data/reminders.dart';
import '../l10n/strings.dart';
import 'day_key.dart';

// Morning and evening adhkar -------------------------------------------------

/// Which routine: morning (after Fajr) or evening (after Asr).
enum AdhkarSlot {
  morning(PrayerName.fajr, adhkarMorningReminderId),
  evening(PrayerName.asr, adhkarEveningReminderId);

  const AdhkarSlot(this.after, this.reminderId);

  /// The prayer the reminder follows.
  final PrayerName after;
  final int reminderId;

  /// Settings keys: the chosen list, the reminder and the day it was done.
  String get listKey => switch (this) {
    morning => 'adhkarMorning',
    evening => 'adhkarEvening',
  };
  String get reminderKey => '${listKey}Reminder';
  String get doneKey => '${listKey}Done';
}

/// One line of a routine: a bundled phrase (`dhikr:<id>` from
/// `assets/content/dhikr.json`) or one of the user's own duas (`dua:<id>`),
/// said [count] times. The app stores only these references, never text.
typedef AdhkarItem = ({String ref, int count});

/// Counts offered for a line.
const adhkarCounts = [1, 3, 7, 10, 33, 100];

List<AdhkarItem> decodeAdhkar(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  try {
    return [
      for (final m in (jsonDecode(raw) as List).cast<Map>())
        if (m['ref'] is String && m['n'] is int && (m['n'] as int) > 0)
          (ref: m['ref'] as String, count: m['n'] as int),
    ];
  } on FormatException {
    return [];
  } on TypeError {
    return [];
  }
}

String encodeAdhkar(List<AdhkarItem> items) => jsonEncode([
  for (final i in items) {'ref': i.ref, 'n': i.count},
]);

/// When the reminder fires: `off`, after the prayer, or a set `HH:mm`.
sealed class AdhkarReminder {
  const AdhkarReminder();
  static AdhkarReminder parse(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'off') return const ReminderOff();
    if (raw == 'prayer') return const AfterPrayer();
    final ok = RegExp(r'^\d{2}:\d{2}$').hasMatch(raw);
    return ok ? AtTime(raw) : const ReminderOff();
  }
}

class ReminderOff extends AdhkarReminder {
  const ReminderOff();
}

class AfterPrayer extends AdhkarReminder {
  const AfterPrayer();
}

class AtTime extends AdhkarReminder {
  const AtTime(this.time);
  final String time;
}

/// Minutes after the prayer time that the adhkar reminder comes.
const adhkarAfterPrayer = Duration(minutes: 15);

/// Minutes after Isha that the check-in reminder comes.
const checkinAfterIsha = Duration(minutes: 30);

/// Days of after-prayer reminders scheduled ahead (rebuilt daily).
const practiceReminderDays = 7;

/// Adhkar and check-in reminders for [days] of prayer times starting today.
/// After-prayer reminders already past [now] are left out.
List<PracticeReminder> practiceReminders({
  required Map<AdhkarSlot, AdhkarReminder> adhkar,
  required bool checkin,
  required List<PrayerDay> days,
  required DateTime now,
}) {
  final out = <PracticeReminder>[];
  final titles = {
    AdhkarSlot.morning: tr('Morning adhkar'),
    AdhkarSlot.evening: tr('Evening adhkar'),
  };
  final body = tr('Your list is ready when you are.');
  for (final slot in AdhkarSlot.values) {
    switch (adhkar[slot] ?? const ReminderOff()) {
      case AtTime(:final time):
        out.add((
          id: slot.reminderId,
          time: time,
          at: null,
          title: titles[slot]!,
          body: body,
        ));
      case AfterPrayer():
        for (final d in days) {
          final at = d[slot.after].add(adhkarAfterPrayer);
          if (at.isAfter(now)) {
            out.add((
              id: slot.reminderId,
              time: null,
              at: at,
              title: titles[slot]!,
              body: body,
            ));
          }
        }
      case ReminderOff():
    }
  }
  if (checkin) {
    for (final d in days) {
      final at = d[PrayerName.isha].add(checkinAfterIsha);
      if (at.isAfter(now)) {
        out.add((
          id: checkinReminderId,
          time: null,
          at: at,
          title: tr('Night check-in'),
          body: tr('A minute to close the day.'),
        ));
      }
    }
  }
  return out;
}

// Night check-in -------------------------------------------------------------

/// The check-in card shows from Isha until midnight of [today].
bool inCheckinWindow(DateTime now, String today, DateTime? isha) =>
    isha != null && dayKey(now) == today && !now.isBefore(isha);

// Paused days and counts -----------------------------------------------------

typedef Counts = ({int done, int of});

/// Prayers logged on the [days] that count, of five a day. Paused (excused)
/// days leave both numbers (FR-18).
Counts prayerCounts(
  Map<String, Set<String>> logs,
  Iterable<String> days,
  Set<String> paused,
) {
  var done = 0, of = 0;
  for (final d in days) {
    if (paused.contains(d)) continue;
    of += 5;
    done += (logs[d] ?? const <String>{})
        .where((p) => fivePrayers.any((f) => f.name == p))
        .length;
  }
  return (done: done, of: of);
}

/// Days among [days] with [hit], paused days left out of both numbers.
Counts dayCounts(
  Iterable<String> days,
  bool Function(String day) hit,
  Set<String> paused,
) {
  var done = 0, of = 0;
  for (final d in days) {
    if (paused.contains(d)) continue;
    of++;
    if (hit(d)) done++;
  }
  return (done: done, of: of);
}

// Seasonal cards -------------------------------------------------------------

enum Season { dhulHijjah, jumuah, ayyamBid }

/// A card for today: [key] names the season it belongs to, so hiding it
/// lasts until the next one. [day] is the Hijri day where it matters and
/// [dates] the Gregorian days it points to.
typedef SeasonalCard = ({
  Season season,
  String key,
  int day,
  List<String> dates,
  bool fastDay,
});

/// The seasonal cards for [today] with the user's Hijri [offset]. Only
/// dates; the app adds no rulings or texts.
List<SeasonalCard> seasonalCards(String today, {int offset = 0}) {
  final date = parseDayKey(today);
  final h = hijriDate(date, offset: offset);
  final out = <SeasonalCard>[];
  if (h.month == 12 && h.day <= 10) {
    out.add((
      season: Season.dhulHijjah,
      key: 'dhulhijjah-${h.year}',
      day: h.day,
      // The 9th and the 10th of Dhul Hijjah.
      dates: [shiftDay(today, 9 - h.day), shiftDay(today, 10 - h.day)],
      fastDay: h.day <= 9,
    ));
  }
  if (date.weekday == DateTime.friday) {
    out.add((
      season: Season.jumuah,
      key: 'jumuah-$today',
      day: h.day,
      dates: [today],
      fastDay: false,
    ));
  }
  // Not shown in Ramadan or Dhul Hijjah (left for a scholar to review).
  if (h.month != 9 && h.month != 12 && h.day >= 12 && h.day <= 15) {
    final first = shiftDay(today, 13 - h.day);
    out.add((
      season: Season.ayyamBid,
      key: 'bid-${h.year}-${h.month}',
      day: h.day,
      dates: [first, shiftDay(first, 1), shiftDay(first, 2)],
      fastDay: h.day >= 13,
    ));
  }
  return out;
}

/// Hidden season keys, newest last, from the `seasonHidden` setting.
List<String> hiddenSeasons(String? raw) => raw == null || raw.isEmpty
    ? []
    : raw.split(',').where((s) => s.isNotEmpty).toList();

/// Adds [key], keeping the last 12 so the setting stays small.
String hideSeason(String? raw, String key) {
  final list = hiddenSeasons(raw)..remove(key);
  list.add(key);
  return list.skip(list.length > 12 ? list.length - 12 : 0).join(',');
}
