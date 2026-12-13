import 'package:flutter/material.dart';

/// A place the bottom bar can hold. The four core places are tabs of their
/// own (a shell branch); the rest are screens under More or Prayer that the
/// user may pin.
class NavDest {
  const NavDest(
    this.id,
    this.key,
    this.icon,
    this.label,
    this.title,
    this.route, {
    this.branch,
  });

  /// Stored in the `tabBar` setting.
  final String id;

  /// English name for test keys (`tab-<key>`), whatever the UI language.
  final String key;
  final IconData icon;

  /// Short label under the icon (English key for `tr`).
  final String label;

  /// Full name in the tab bar settings.
  final String title;

  /// Where the tab goes.
  final String route;

  /// Shell branch index for the core tabs, null for pinned screens.
  final int? branch;
}

const moreDest = NavDest(
  'more',
  'More',
  Icons.more_horiz,
  'More',
  'More',
  '/more',
  branch: 4,
);

/// Everything that can be pinned, in the order offered in Settings.
const navDests = <NavDest>[
  NavDest(
    'today',
    'Today',
    Icons.wb_sunny_outlined,
    'Today',
    'Today',
    '/today',
    branch: 0,
  ),
  NavDest(
    'prayer',
    'Prayer',
    Icons.mosque_outlined,
    'Prayer',
    'Prayer times',
    '/prayer',
    branch: 1,
  ),
  NavDest(
    'habits',
    'Habits',
    Icons.check,
    'Habits',
    'Habits',
    '/habits',
    branch: 2,
  ),
  NavDest(
    'journal',
    'Journal',
    Icons.edit_outlined,
    'Journal',
    'Journal',
    '/journal',
    branch: 3,
  ),
  NavDest(
    'listen',
    'Quran',
    Icons.headphones_outlined,
    'Quran',
    'Listen to the Quran',
    '/more/listen',
  ),
  NavDest(
    'quran',
    'Khatm',
    Icons.menu_book_outlined,
    'Khatm',
    'Quran reading',
    '/more/quran',
  ),
  NavDest(
    'mushaf',
    'Quran text',
    Icons.chrome_reader_mode_outlined,
    'Quran text',
    'Read the Quran',
    '/more/mushaf',
  ),
  NavDest(
    'tasbih',
    'Tasbih',
    Icons.touch_app_outlined,
    'Tasbih',
    'Tasbih',
    '/more/tasbih',
  ),
  NavDest(
    'qibla',
    'Qibla',
    Icons.explore_outlined,
    'Qibla',
    'Qibla',
    '/prayer/qibla',
  ),
  NavDest(
    'adhkar',
    'Adhkar',
    Icons.wb_twilight_outlined,
    'Adhkar',
    'Morning and evening',
    '/more/adhkar',
  ),
  NavDest(
    'fasting',
    'Fasting',
    Icons.nightlight_outlined,
    'Fasting',
    'Fasting',
    '/more/fasting',
  ),
  NavDest('duas', 'Duas', Icons.spa_outlined, 'Duas', 'My duas', '/more/duas'),
  NavDest(
    'calendar',
    'Calendar',
    Icons.calendar_month_outlined,
    'Calendar',
    'Calendar',
    '/more/calendar',
  ),
  NavDest(
    'reflect',
    'Reflect',
    Icons.insights_outlined,
    'Reflect',
    'Reflect',
    '/more/reflect',
  ),
  NavDest(
    'saved',
    'Saved',
    Icons.bookmark_border,
    'Saved',
    'Saved',
    '/more/saved',
  ),
  NavDest(
    'activities',
    'Activities',
    Icons.directions_walk,
    'Activities',
    'Activities',
    '/more/activities',
  ),
  NavDest(
    'mosques',
    'Mosques',
    Icons.mosque_outlined,
    'Mosques',
    'Mosques nearby',
    '/more/mosques',
  ),
  NavDest(
    'zakat',
    'Zakat',
    Icons.calculate_outlined,
    'Zakat',
    'Zakat calculator',
    '/more/zakat',
  ),
  NavDest(
    'sadaqah',
    'Sadaqah',
    Icons.volunteer_activism_outlined,
    'Sadaqah',
    'Sadaqah',
    '/more/sadaqah',
  ),
];

/// Pinned when the user has not chosen: the daily loop plus the Quran.
const defaultTabIds = ['today', 'prayer', 'listen', 'habits', 'journal'];

/// The bar scrolls past this, but a longer bar is hard to use.
const maxPinned = 8;

NavDest? destById(String id) {
  for (final d in navDests) {
    if (d.id == id) return d;
  }
  return null;
}

/// The pinned places from the `tabBar` setting, in order. Today is always
/// kept (it is home); unknown ids are dropped. More is not included: the
/// bar always ends with it.
List<NavDest> pinnedDests(String? raw) {
  final ids = raw == null || raw.trim().isEmpty
      ? defaultTabIds
      : raw.split(',').map((s) => s.trim());
  final out = <NavDest>[];
  for (final id in ids) {
    final d = destById(id);
    if (d != null && !out.contains(d)) out.add(d);
  }
  if (!out.any((d) => d.id == 'today')) out.insert(0, navDests.first);
  return out.take(maxPinned).toList();
}

String encodeTabs(List<NavDest> dests) => dests.map((d) => d.id).join(',');

/// The pinned place to highlight at [path]: the one whose route matches it
/// most closely, or null (More is then highlighted).
NavDest? selectedDest(List<NavDest> pinned, String path) {
  NavDest? best;
  for (final d in pinned) {
    final hit = path == d.route || path.startsWith('${d.route}/');
    if (hit && (best == null || d.route.length > best.route.length)) {
      best = d;
    }
  }
  return best;
}
