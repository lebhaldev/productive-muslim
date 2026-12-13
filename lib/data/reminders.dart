import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../l10n/strings.dart';

/// How one prayer's alert sounds (setting `alert_<prayer>`).
enum PrayerAlert {
  silent('Silent'),
  sound('Notification sound'),
  adhan('Adhan sound');

  const PrayerAlert(this.label);
  final String label;

  static PrayerAlert parse(String? s) =>
      values.firstWhere((a) => a.name == s, orElse: () => sound);

  ReminderKind get kind => switch (this) {
    silent => ReminderKind.prayerSilent,
    sound => ReminderKind.prayerSound,
    adhan => ReminderKind.prayerAdhan,
  };
}

/// Minutes before each prayer for the optional early reminder (0 is off).
const prayerBeforeOptions = [0, 5, 10, 15, 30];

/// What a notification is for; each kind has its own Android channel.
enum ReminderKind {
  daily,
  habit,
  prayerSilent,
  prayerSound,
  prayerAdhan,
  prayerBefore,
  practice,
}

/// One repeating daily notification.
class Reminder {
  const Reminder({
    required this.id,
    required this.time,
    required this.title,
    required this.body,
    this.at,
    this.kind = ReminderKind.daily,
  });

  final int id;
  final String time; // HH:mm local
  final ReminderKind kind;

  /// Set for a one-off reminder (prayer times); null repeats daily at [time].
  final DateTime? at;
  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.id == id &&
      other.time == time &&
      other.title == title &&
      other.body == body &&
      other.at == at &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, time, title, body, at, kind);

  @override
  String toString() => 'Reminder($id $time $title)';
}

const dailyReminderId = 0;

/// Prayer reminders use ids 2000 + day * 5 + prayer index.
const prayerReminderBase = 2000;

/// Early reminders ("Asr in 10 min") use ids 3000 + the same index.
const prayerBeforeBase = 3000;

/// Morning and evening adhkar and the night check-in at a set time repeat
/// daily with these ids.
const adhkarMorningReminderId = 2901;
const adhkarEveningReminderId = 2902;
const checkinReminderId = 2903;

/// The same reminders tied to a prayer time are one-offs from this id.
const practiceReminderBase = 4000;

/// An adhkar or check-in reminder: [time] (HH:mm) repeats daily under [id];
/// [at] is a one-off after a prayer.
typedef PracticeReminder = ({
  int id,
  String? time,
  DateTime? at,
  String title,
  String body,
});

/// The full set of reminders implied by settings and habits. Archived habits
/// and habits without a time get none. With [beforeMinutes] above 0 each
/// prayer also gets a quiet reminder that many minutes ahead.
List<Reminder> planReminders({
  required String? dailyTime,
  required List<({int id, String name, String? time, bool archived})> habits,
  List<({String name, DateTime at, String place, PrayerAlert alert})> prayers =
      const [],
  int beforeMinutes = 0,
  List<PracticeReminder> practice = const [],
}) => [
  if (dailyTime != null)
    Reminder(
      id: dailyReminderId,
      time: dailyTime,
      title: tr('Your day in Nurday'),
      body: tr('Check your habits and write a few lines.'),
    ),
  for (final h in habits)
    if (!h.archived && h.time != null)
      Reminder(
        id: 1000 + h.id,
        time: h.time!,
        title: h.name,
        body: tr('Time for: {0}', [h.name]),
        kind: ReminderKind.habit,
      ),
  for (final (i, p) in prayers.indexed) ...[
    if (beforeMinutes > 0)
      Reminder(
        id: prayerBeforeBase + i,
        time: _hhmm(p.at.subtract(Duration(minutes: beforeMinutes))),
        title: p.name,
        body: tr('{0} in {1} min · {2}', [p.name, beforeMinutes, p.place]),
        at: p.at.subtract(Duration(minutes: beforeMinutes)),
        kind: ReminderKind.prayerBefore,
      ),
    Reminder(
      id: prayerReminderBase + i,
      time: _hhmm(p.at),
      title: p.name,
      body: tr('{0} at {1} · {2}', [p.name, _hhmm(p.at), p.place]),
      at: p.at,
      kind: p.alert.kind,
    ),
  ],
  for (final (i, p) in practice.where((p) => p.at != null).indexed)
    Reminder(
      id: practiceReminderBase + i,
      time: _hhmm(p.at!),
      title: p.title,
      body: p.body,
      at: p.at,
      kind: ReminderKind.practice,
    ),
  for (final p in practice)
    if (p.at == null && p.time != null)
      Reminder(
        id: p.id,
        time: p.time!,
        title: p.title,
        body: p.body,
        kind: ReminderKind.practice,
      ),
];

/// Adhkar and check-in reminders have their own quiet channel.
bool isPracticeReminder(Reminder r) => r.kind == ReminderKind.practice;

/// The phone's own alarm sound, used for "Adhan sound". (No adhan recording
/// is bundled: none with a licence clear enough to redistribute was found.)
const adhanSoundUri = 'content://settings/system/alarm_alert';

/// How long the adhan alert may keep sounding before it ends by itself.
const adhanMaxDuration = Duration(minutes: 4);

/// Android's Notification.FLAG_INSISTENT: the sound repeats until the
/// notification is stopped, opened or times out.
const _flagInsistent = 4;

/// The Android notification for each kind. A channel's sound and importance
/// are fixed once Android creates it, so each alert style has its own
/// channel. No full-screen intent: Play restricts it to alarm and call apps.
AndroidNotificationDetails androidDetails(ReminderKind kind) => switch (kind) {
  ReminderKind.daily => AndroidNotificationDetails(
    'daily',
    tr('Daily reminder'),
    importance: Importance.defaultImportance,
  ),
  ReminderKind.habit => AndroidNotificationDetails(
    'habits',
    tr('Habit reminders'),
    importance: Importance.defaultImportance,
  ),
  ReminderKind.prayerSound => AndroidNotificationDetails(
    'prayer',
    tr('Prayer times'),
    importance: Importance.high,
    priority: Priority.high,
    visibility: NotificationVisibility.public,
  ),
  ReminderKind.prayerSilent => AndroidNotificationDetails(
    'prayer_silent',
    tr('Prayer times (silent)'),
    importance: Importance.low,
    playSound: false,
    enableVibration: false,
    visibility: NotificationVisibility.public,
  ),
  ReminderKind.prayerAdhan => AndroidNotificationDetails(
    'prayer_adhan',
    tr('Prayer times (adhan)'),
    channelDescription: tr('Sounds like an alarm at each prayer time.'),
    importance: Importance.high,
    priority: Priority.max,
    sound: const UriAndroidNotificationSound(adhanSoundUri),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.public,
    additionalFlags: Int32List.fromList([_flagInsistent]),
    timeoutAfter: adhanMaxDuration.inMilliseconds,
    actions: [
      AndroidNotificationAction('stop', tr('Stop'), cancelNotification: true),
    ],
  ),
  ReminderKind.practice => AndroidNotificationDetails(
    'practice',
    tr('Adhkar and check-in'),
    importance: Importance.defaultImportance,
  ),
  ReminderKind.prayerBefore => AndroidNotificationDetails(
    'prayer_before',
    tr('Before prayer times'),
    importance: Importance.defaultImportance,
    visibility: NotificationVisibility.public,
  ),
};

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The reminders in [plan] that can still be scheduled at [now]: one-off
/// reminders (prayer alerts) whose time has passed are dropped, because the
/// notification plugin rejects a date in the past.
List<Reminder> upcomingReminders(List<Reminder> plan, DateTime now) => [
  for (final r in plan)
    if (r.at == null || r.at!.isAfter(now)) r,
];

/// Runs [apply] for one value at a time. A value added while another is being
/// applied waits; if more arrive meanwhile only the latest is applied, so an
/// older plan can never overwrite a newer one. Each returned future completes
/// once the value it added, or a newer one, has been applied.
class LatestOnlyQueue<T> {
  LatestOnlyQueue(this._apply);
  final Future<void> Function(T value) _apply;

  bool _busy = false;
  bool _hasNext = false;
  T? _next;
  Completer<void>? _waiting;

  Future<void> add(T value) {
    _next = value;
    _hasNext = true;
    final done = _waiting ??= Completer<void>();
    if (!_busy) _drain();
    return done.future;
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (_hasNext) {
        final value = _next as T;
        _hasNext = false;
        _next = null;
        final done = _waiting;
        _waiting = null;
        try {
          await _apply(value);
          done?.complete();
        } catch (e, st) {
          done?.completeError(e, st);
        }
      }
    } finally {
      _busy = false;
    }
  }
}

abstract class ReminderScheduler {
  /// Asks for the notification permission. Call only from a user action.
  Future<bool> requestPermission();

  /// Replaces every scheduled reminder with [plan]. Never prompts.
  Future<void> sync(List<Reminder> plan);

  /// Whether prayer alerts can fire at the exact minute (Android's
  /// "Alarms & reminders" access). Without it they may arrive late.
  Future<bool> canExact();

  /// Opens Android's "Alarms & reminders" screen. Call only on a tap.
  Future<void> requestExact();

  /// Shows a notification now, so the user can check they arrive.
  Future<void> test();

  /// Sounds the adhan alert now, with its Stop button.
  Future<void> testAdhan();
}

/// Local notifications only; nothing leaves the phone.
class LocalReminderScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  late final _queue = LatestOnlyQueue<List<Reminder>>(_apply);

  Future<void> _init() async {
    // Re-read the zone every time so travel or a zone change is picked up.
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      if (!_ready) tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Keep the previous zone.
    }
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.requestNotificationsPermission() ?? true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> canExact() async {
    await _init();
    return await _android?.canScheduleExactNotifications() ?? true;
  }

  @override
  Future<void> requestExact() async {
    await _init();
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<void> test() async {
    await _init();
    await _plugin.show(
      id: 1,
      title: 'Nurday',
      body: tr('Notifications work. Prayer alerts will look like this.'),
      notificationDetails: NotificationDetails(
        android: androidDetails(ReminderKind.prayerSound),
      ),
    );
  }

  @override
  Future<void> testAdhan() async {
    await _init();
    await _plugin.show(
      id: 2,
      title: 'Nurday',
      body: tr('This is the adhan alert. Tap Stop to end it.'),
      notificationDetails: NotificationDetails(
        android: androidDetails(ReminderKind.prayerAdhan),
      ),
    );
  }

  /// Calls overlap when settings change quickly or the app resumes; they are
  /// queued so a cancel from one never lands between the schedules of another.
  @override
  Future<void> sync(List<Reminder> plan) => _queue.add(plan);

  Future<void> _apply(List<Reminder> plan) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    // Prayer alerts are exact when Android allows it, so Fajr is not late;
    // otherwise inexact, which can drift by some minutes in Doze.
    final exact = await canExact();
    for (final r in upcomingReminders(plan, DateTime.now())) {
      // One failure (a time that passed meanwhile, a bad value) must not
      // stop the reminders after it from being scheduled.
      try {
        await _schedule(r, exact);
      } catch (_) {}
    }
  }

  Future<void> _schedule(Reminder r, bool exact) async {
    // Adhkar and check-in reminders are gentle, so inexact is enough.
    final precise = exact && r.kind != ReminderKind.practice;
    if (r.at != null) {
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: tz.TZDateTime.from(r.at!, tz.local),
        title: r.title,
        body: r.body,
        notificationDetails: NotificationDetails(
          android: androidDetails(r.kind),
        ),
        androidScheduleMode: precise
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
      return;
    }
    final parts = r.time.split(':').map(int.parse).toList();
    final now = tz.TZDateTime.now(tz.local);
    var at = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      parts[0],
      parts[1],
    );
    if (!at.isAfter(now)) {
      // Build tomorrow's wall-clock time, so DST changes don't shift it.
      at = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day + 1,
        parts[0],
        parts[1],
      );
    }
    await _plugin.zonedSchedule(
      id: r.id,
      scheduledDate: at,
      title: r.title,
      body: r.body,
      notificationDetails: NotificationDetails(android: androidDetails(r.kind)),
      // Inexact is enough for a gentle reminder and needs no extra permission.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }
}
