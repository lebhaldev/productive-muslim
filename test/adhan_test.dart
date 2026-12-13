import 'dart:convert';
import 'dart:math';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nurday/app/app_settings.dart';
import 'package:nurday/data/home_widget_sync.dart';
import 'package:nurday/data/prayer/prayer.dart';
import 'package:nurday/data/reminders.dart';

/// Sun altitude in degrees at [utc] (NOAA solar position formulas), to check
/// the Morocco angles independently of the adhan library.
double sunAltitude(DateTime utc, double lat, double lon) {
  double rad(double d) => d * pi / 180;
  double deg(double r) => r * 180 / pi;
  final jd = utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
  final t = (jd - 2451545.0) / 36525.0;
  final l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)) % 360;
  final m = 357.52911 + t * (35999.05029 - 0.0001537 * t);
  final e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t);
  final mr = rad(m);
  final c =
      sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t)) +
      sin(2 * mr) * (0.019993 - 0.000101 * t) +
      sin(3 * mr) * 0.000289;
  final omega = 125.04 - 1934.136 * t;
  final lambda = l0 + c - 0.00569 - 0.00478 * sin(rad(omega));
  final eps0 =
      23 +
      (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60;
  final eps = eps0 + 0.00256 * cos(rad(omega));
  final decl = asin(sin(rad(eps)) * sin(rad(lambda)));
  final y = pow(tan(rad(eps / 2)), 2).toDouble();
  final eqTime =
      4 *
      deg(
        y * sin(2 * rad(l0)) -
            2 * e * sin(mr) +
            4 * e * y * sin(mr) * cos(2 * rad(l0)) -
            0.5 * y * y * sin(4 * rad(l0)) -
            1.25 * e * e * sin(2 * mr),
      );
  final minutes = utc.hour * 60 + utc.minute + utc.second / 60;
  final trueSolar = (minutes + eqTime + 4 * lon) % 1440;
  final ha = trueSolar / 4 - 180;
  final zenith = acos(
    sin(rad(lat)) * sin(decl) + cos(rad(lat)) * cos(decl) * cos(rad(ha)),
  );
  return 90 - deg(zenith);
}

void main() {
  group('Morocco (Habous) method', () {
    const lat = 33.5731, lon = -7.5898; // Casablanca

    test('is the default for Morocco and parses by name', () {
      expect(PrayerMethod.forCountry('MA'), PrayerMethod.morocco);
      expect(PrayerMethod.forCountry('ma'), PrayerMethod.morocco);
      expect(PrayerMethod.parse('morocco'), PrayerMethod.morocco);
      final p = PrayerMethod.morocco.parameters();
      expect(p.fajrAngle, 19);
      expect(p.ishaAngle, 17);
    });

    for (final date in [
      DateTime(2026, 3, 20),
      DateTime(2026, 6, 21),
      DateTime(2026, 12, 21),
    ]) {
      test('Casablanca Fajr is at 19° and Isha at 17° on $date', () {
        final day = prayerDay(
          lat: lat,
          lon: lon,
          date: date,
          method: PrayerMethod.morocco,
        );
        // Times are rounded to the minute; the sun moves about 0.2° a
        // minute at twilight here, so half a degree is a couple of minutes.
        expect(
          sunAltitude(day[PrayerName.fajr].toUtc(), lat, lon),
          closeTo(-19, 0.5),
        );
        expect(
          sunAltitude(day[PrayerName.isha].toUtc(), lat, lon),
          closeTo(-17, 0.5),
        );
        expect(
          sunAltitude(day[PrayerName.maghrib].toUtc(), lat, lon),
          closeTo(-0.833, 0.5),
        );
        // A steeper Fajr angle than Muslim World League (18°) is earlier.
        final mwl = prayerDay(lat: lat, lon: lon, date: date);
        final earlier = mwl[PrayerName.fajr]
            .difference(day[PrayerName.fajr])
            .inMinutes;
        expect(earlier, inInclusiveRange(3, 8));
      });
    }

    test('mosque adjustments still apply', () {
      final base = prayerDay(
        lat: lat,
        lon: lon,
        date: DateTime(2026, 3, 20),
        method: PrayerMethod.morocco,
      );
      final moved = prayerDay(
        lat: lat,
        lon: lon,
        date: DateTime(2026, 3, 20),
        method: PrayerMethod.morocco,
        adjust: {PrayerName.dhuhr: 5, PrayerName.isha: -3},
      );
      expect(
        moved[PrayerName.dhuhr].difference(base[PrayerName.dhuhr]).inMinutes,
        5,
      );
      expect(
        moved[PrayerName.isha].difference(base[PrayerName.isha]).inMinutes,
        -3,
      );
    });
  });

  group('prayer alert settings', () {
    test('each prayer has its own sound, notification sound by default', () {
      final s = AppSettings(const {'alert_fajr': 'adhan', 'alert_asr': 'x'});
      expect(s.prayerAlert(PrayerName.fajr), PrayerAlert.adhan);
      expect(s.prayerAlert(PrayerName.asr), PrayerAlert.sound);
      expect(s.prayerAlert(PrayerName.isha), PrayerAlert.sound);
    });

    test('the early reminder takes only offered values', () {
      expect(const AppSettings({}).prayerBefore, 0);
      expect(const AppSettings({'prayerBefore': '15'}).prayerBefore, 15);
      expect(const AppSettings({'prayerBefore': '7'}).prayerBefore, 0);
    });
  });

  group('prayer reminders', () {
    final at = DateTime(2026, 10, 5, 18, 29);

    test('each prayer gets its alert kind, plus an early reminder', () {
      final plan = planReminders(
        dailyTime: null,
        habits: const [],
        prayers: [
          (name: 'Maghrib', at: at, place: 'Rabat', alert: PrayerAlert.adhan),
          (
            name: 'Isha',
            at: at.add(const Duration(hours: 1)),
            place: 'Rabat',
            alert: PrayerAlert.silent,
          ),
        ],
        beforeMinutes: 10,
      );
      expect(plan.map((r) => (r.id, r.kind)).toList(), [
        (prayerBeforeBase, ReminderKind.prayerBefore),
        (prayerReminderBase, ReminderKind.prayerAdhan),
        (prayerBeforeBase + 1, ReminderKind.prayerBefore),
        (prayerReminderBase + 1, ReminderKind.prayerSilent),
      ]);
      expect(plan.first.at, DateTime(2026, 10, 5, 18, 19));
      expect(plan.first.body, 'Maghrib in 10 min · Rabat');
    });

    test('no early reminders when off', () {
      final plan = planReminders(
        dailyTime: null,
        habits: const [],
        prayers: [
          (name: 'Fajr', at: at, place: 'Rabat', alert: PrayerAlert.sound),
        ],
      );
      expect(plan.single.kind, ReminderKind.prayerSound);
    });

    test('the adhan sounds like an alarm, without a full-screen intent', () {
      final d = androidDetails(ReminderKind.prayerAdhan);
      expect(d.channelId, 'prayer_adhan');
      expect(d.importance, Importance.high);
      expect(d.audioAttributesUsage, AudioAttributesUsage.alarm);
      expect(d.category, AndroidNotificationCategory.alarm);
      expect(d.visibility, NotificationVisibility.public);
      expect(d.fullScreenIntent, isFalse);
      expect((d.sound! as UriAndroidNotificationSound).sound, adhanSoundUri);
      // FLAG_INSISTENT keeps it sounding until Stop, up to a limit.
      expect(d.additionalFlags, contains(4));
      expect(d.timeoutAfter, adhanMaxDuration.inMilliseconds);
      expect(d.actions!.single.id, 'stop');
      expect(d.actions!.single.cancelNotification, isTrue);
    });

    test('silent alerts make no sound and every style has its own channel', () {
      final silent = androidDetails(ReminderKind.prayerSilent);
      expect(silent.playSound, isFalse);
      expect(silent.enableVibration, isFalse);
      final ids = {
        for (final k in ReminderKind.values) androidDetails(k).channelId,
      };
      expect(ids, hasLength(ReminderKind.values.length));
      // The existing channel keeps its id so the user's settings stay.
      expect(androidDetails(ReminderKind.prayerSound).channelId, 'prayer');
    });
  });

  group('home-screen widgets', () {
    final day = prayerDay(
      lat: 33.5731,
      lon: -7.5898,
      date: DateTime(2026, 3, 1),
    );

    test('Ramadan counts down to suhoor and iftar, other days to prayers', () {
      final ramadan = countdownEvents([(day: day, ramadan: true)]);
      expect(ramadan.map((e) => (e.header, e.name)).toList(), [
        ('Suhoor ends in', 'Fajr'),
        ('Iftar in', 'Maghrib'),
      ]);
      expect(ramadan.last.at, day[PrayerName.maghrib]);
      final normal = countdownEvents([(day: day, ramadan: false)]);
      expect(normal, hasLength(5));
      expect(normal.every((e) => e.header == 'Next prayer'), isTrue);
    });

    test('widgets redraw at each time and at midnight', () {
      final data = widgetData(
        times: [(name: 'Fajr', at: day[PrayerName.fajr])],
        title: 'Next prayer',
        empty: '',
        place: '',
        habitsUntil: DateTime(2026, 3, 2),
        events: countdownEvents([(day: day, ramadan: true)]),
      );
      expect(jsonDecode(data['rd_events']!), hasLength(2));
      expect(widgetUpdateTimes(data), [
        day[PrayerName.fajr],
        day[PrayerName.maghrib],
        DateTime(2026, 3, 2),
      ]);
    });

    test('the habits widget link opens Habits', () {
      expect(routeForWidgetLink(Uri.parse('nurday://habits')), '/habits');
      expect(routeForWidgetLink(Uri.parse('https://habits')), isNull);
      expect(routeForWidgetLink(Uri.parse('nurday://other')), isNull);
    });
  });
}
