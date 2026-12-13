import 'package:flutter/material.dart' show ThemeMode;

import '../data/content/quran_client.dart';
import '../data/prayer/prayer.dart';
import '../data/reminders.dart' show PrayerAlert, prayerBeforeOptions;
import '../l10n/strings.dart';
import 'theme.dart';

export '../l10n/strings.dart' show AppLanguage;

/// Typed view over the key/value settings table.
class AppSettings {
  const AppSettings(this.raw);
  final Map<String, String> raw;

  bool get showFaith => raw['faith'] != 'false';
  bool get fahrenheit => raw['unit'] == 'F';

  /// FR-17: `N of the last 7 days` on habits (on by default).
  bool get showConsistency => raw['showConsistency'] != 'false';

  /// The one-time consistency hadith card on Habits was closed.
  bool get consistencyCardClosed => raw['consistencyCard'] == 'closed';

  /// Day key on which `Not now` hid the mood reply (FR-19).
  String? get moodReplyHiddenOn => raw['moodReplyHidden'];

  /// The first-run steps were finished or skipped.
  bool get onboarded => raw['onboarded'] == 'true';

  /// UI language (FR-21): null follows the phone.
  AppLanguage get language => AppLanguage.parse(raw['language']);

  /// The colour theme was chosen on first run (or skipped there).
  // Version 2: the colour step came back with the nine featured themes
  // (7 Nov 2026), so phones that picked before see it once more.
  bool get themePicked => raw['themePicked2'] == 'true';
  bool get journalLock => raw['journalLock'] == 'true';
  bool get driveBackup => raw['driveBackup'] == 'true';
  DateTime? get driveLastBackup =>
      DateTime.tryParse(raw['driveLastBackup'] ?? '');
  Translation get translation => Translation.parse(raw['translation']);
  String get city => raw['city'] ?? '';
  double? get lat => double.tryParse(raw['lat'] ?? '');
  double? get lon => double.tryParse(raw['lon'] ?? '');

  /// Name shown for a picked city or "Use my location" (reverse geocoded).
  String? get placeName =>
      (raw['placeName'] ?? '').isEmpty ? null : raw['placeName'];
  String? get countryCode =>
      (raw['countryCode'] ?? '').isEmpty ? null : raw['countryCode'];
  String get dailyReminder => raw['dailyReminder'] ?? '07:30';
  // Off until the user turns it on, so first launch shows no prompt.
  bool get dailyReminderOn => raw['dailyReminderOn'] == 'true';

  ColorTheme get colorTheme => ColorTheme.values.firstWhere(
    (t) => t.name == raw['colorTheme'],
    orElse: () => ColorTheme.fallback,
  );

  /// Days added to the calculated Hijri date (−2…+2).
  int get hijriOffset =>
      (int.tryParse(raw['hijriOffset'] ?? '') ?? 0).clamp(-2, 2);

  /// Minutes added to one prayer time (−30…+30), to match the local mosque.
  int prayerAdjust(PrayerName p) =>
      (int.tryParse(raw['adjust_${p.name}'] ?? '') ?? 0).clamp(-30, 30);

  Map<PrayerName, int> get prayerAdjustments => {
    for (final p in PrayerName.values) p: prayerAdjust(p),
  };

  AppFont get appFont => AppFont.parse(raw['appFont']);
  ArabicFont get arabicFont => ArabicFont.parse(raw['arabicFont']);

  ThemeMode get themeMode => switch (raw['themeMode']) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  /// Null until the user picks one; then the country default applies.
  PrayerMethod? get chosenPrayerMethod => raw['prayerMethod'] == null
      ? null
      : PrayerMethod.parse(raw['prayerMethod']);
  AsrMadhab get madhab => AsrMadhab.parse(raw['madhab']);
  HighLatitude get highLatitude => HighLatitude.parse(raw['highLatitude']);
  // Off by default, like the daily reminder.
  bool get prayerAlerts => raw['prayerAlerts'] == 'true';

  /// How one prayer's alert sounds: silent, notification sound (default) or
  /// the adhan (alarm-style).
  PrayerAlert prayerAlert(PrayerName p) =>
      PrayerAlert.parse(raw['alert_${p.name}']);

  /// Minutes before each prayer for an early reminder; 0 is off.
  int get prayerBefore {
    final m = int.tryParse(raw['prayerBefore'] ?? '') ?? 0;
    return prayerBeforeOptions.contains(m) ? m : 0;
  }

  /// AlQuran Cloud audio edition used for recitation.
  String get reciter =>
      (raw['reciter'] ?? '').isEmpty ? 'ar.alafasy' : raw['reciter']!;

  /// Seasonal cards on Today (Dhul Hijjah, Jumu'ah, Ayyam al-Bid).
  bool get seasonalCards => raw['seasonalCards'] != 'false';

  /// The night check-in reminder, ~30 minutes after Isha (off by default).
  bool get checkinReminder => raw['checkinReminder'] == 'true';

  /// Day key on which the night check-in was finished.
  String? get checkinDoneOn => raw['checkinDone'];

  /// Content language: Arabic with the English translation, or Arabic only.
  bool get arabicOnly => raw['contentLanguage'] == 'ar';
}
