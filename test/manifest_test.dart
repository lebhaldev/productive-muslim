import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The privacy policy says personal data stays on the phone, so Android's
/// own cloud backup and device transfer must stay off.
void main() {
  test('the advertising ID permission is removed', () {
    final m = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(
      m,
      matches(
        RegExp(
          r'com\.google\.android\.gms\.permission\.AD_ID"\s+tools:node="remove"',
        ),
      ),
    );
  });

  test('Android cloud backup is off', () {
    final m = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(m, contains('android:allowBackup="false"'));
    expect(m, contains('android:fullBackupContent="false"'));
    expect(
      m,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml')
        .readAsStringSync();
    for (final part in ['cloud-backup', 'device-transfer']) {
      final body = rules.split('<$part>')[1].split('</$part>')[0];
      expect(body, contains('<exclude domain="database" path="." />'));
    }
  });

  test('every home-screen widget is declared and its resources exist', () {
    final m = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    const res = 'android/app/src/main/res';
    for (final (cls, info) in [
      ('NextPrayerWidget', 'next_prayer_widget_info'),
      ('HabitsWidget', 'habits_widget_info'),
      ('RamadanWidget', 'ramadan_widget_info'),
    ]) {
      expect(
        m,
        matches(
          RegExp(
            'android:name="\\.$cls"[\\s\\S]*?APPWIDGET_UPDATE'
            '[\\s\\S]*?android:resource="@xml/$info"',
          ),
        ),
        reason: cls,
      );
      final xml = File('$res/xml/$info.xml').readAsStringSync();
      final layout = RegExp(r'@layout/(\w+)').firstMatch(xml)![1]!;
      final desc = RegExp(r'@string/(\w+)').firstMatch(xml)![1]!;
      final layoutXml = File('$res/layout/$layout.xml').readAsStringSync();
      expect(
        File('$res/values/strings.xml').readAsStringSync(),
        contains('name="$desc"'),
      );
      // The Kotlin provider uses this layout and only ids it defines.
      final kt = File('android/app/src/main/kotlin/com/nurday/app/$cls.kt')
          .readAsStringSync();
      expect(kt, contains('class $cls : HomeWidgetProvider()'));
      expect(kt, contains('R.layout.$layout'));
      for (final id in RegExp(r'R\.id\.(\w+)').allMatches(kt)) {
        expect(layoutXml, contains('@+id/${id[1]}'), reason: '$cls ${id[1]}');
      }
    }
    // Scheduled widget redraws (prayer times, midnight) need this receiver.
    expect(
      m,
      contains('es.antonborri.home_widget.HomeWidgetScheduledUpdateReceiver'),
    );
  });

  test('alerts stay within Play policy and the Stop button works', () {
    final m = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    // Full-screen intents and USE_EXACT_ALARM are restricted on Play.
    expect(m, isNot(contains('USE_FULL_SCREEN_INTENT')));
    expect(m, isNot(contains('USE_EXACT_ALARM')));
    expect(m, isNot(contains('REQUEST_IGNORE_BATTERY_OPTIMIZATIONS')));
    expect(m, contains('android.permission.SCHEDULE_EXACT_ALARM'));
    expect(
      m,
      contains(
        'com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver',
      ),
    );
  });
}
