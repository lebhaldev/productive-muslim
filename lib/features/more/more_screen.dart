import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/nav_tabs.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  /// Core tabs taken out of the tab bar are listed here instead.
  static const _core = {
    'prayer': (
      'prayer',
      'Prayer times',
      "Today's times and Qibla",
      Icons.mosque_outlined,
    ),
    'habits': (
      'habits',
      'Habits',
      'Your habits this week',
      Icons.check_circle_outline,
    ),
    'journal': (
      'journal',
      'Journal',
      'Mood, gratitude and notes',
      Icons.edit_outlined,
    ),
  };

  // Prayer times has its own tab; Qibla opens from there.
  static const _practice = [
    (
      'quran',
      'Quran reading',
      'Pages read and your khatm',
      Icons.menu_book_outlined,
    ),
    (
      'mushaf',
      'Read the Quran',
      'Arabic text with translation, offline once opened',
      Icons.chrome_reader_mode_outlined,
    ),
    (
      'listen',
      'Listen to the Quran',
      'Choose a reciter and a surah',
      Icons.headphones_outlined,
    ),
    (
      'tasbih',
      'Tasbih',
      'Count dhikr, one total a day',
      Icons.touch_app_outlined,
    ),
    (
      'adhkar',
      'Morning and evening',
      'Your own adhkar lists with a counter',
      Icons.wb_twilight_outlined,
    ),
    (
      'checkin',
      'Night check-in',
      'Close the day after Isha',
      Icons.bedtime_outlined,
    ),
    (
      'fasting',
      'Fasting',
      'Fasts and make-up counts',
      Icons.nightlight_outlined,
    ),
  ];

  static const _records = [
    (
      'calendar',
      'Calendar',
      'Your days at a glance',
      Icons.calendar_month_outlined,
    ),
    (
      'activities',
      'Activities',
      'Log what you did, grouped by day',
      Icons.directions_walk,
    ),
    ('reflect', 'Reflect', 'Your last 30 days', Icons.insights_outlined),
    ('saved', 'Saved', 'Ayat and hadith you bookmarked', Icons.bookmark_border),
    (
      'duas',
      'My duas',
      'Your own duas, private to this phone',
      Icons.spa_outlined,
    ),
  ];

  static const _tools = [
    (
      'mosques',
      'Mosques nearby',
      'From OpenStreetMap, when you search',
      Icons.mosque_outlined,
    ),
    (
      'zakat',
      'Zakat calculator',
      'Work out zakat on what you hold',
      Icons.calculate_outlined,
    ),
    (
      'sadaqah',
      'Sadaqah',
      'What you give, to whom and when',
      Icons.volunteer_activism_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinned = pinnedDests(settingsOf(ref).raw['tabBar']);
    bool off(String id) => !pinned.any((d) => d.id == id);
    return ScreenBody(
      gap: 20,
      children: [
        ScreenTitle(
          'More',
          trailing: IconButton(
            key: const Key('edit-tabs'),
            tooltip: tr('Edit tab bar'),
            icon: const Icon(Icons.tune),
            onPressed: () => context.go('/settings/tabs'),
          ),
        ),
        _Group(
          kicker: 'Daily practice',
          rows: [
            for (final id in ['prayer', 'habits'])
              if (off(id)) _core[id]!,
            ..._practice,
          ],
        ),
        _Group(
          kicker: 'Your records',
          rows: [if (off('journal')) _core['journal']!, ..._records],
        ),
        const _Group(kicker: 'Tools', rows: _tools),
      ],
    );
  }
}

/// A labelled group of menu rows in one card, divided by hairlines.
class _Group extends StatelessWidget {
  const _Group({required this.kicker, required this.rows});
  final String kicker;
  final List<(String, String, String, IconData)> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
        child: Semantics(header: true, child: Kicker(kicker)),
      ),
      Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, (id, label, sub, icon)) in rows.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 54,
                  color: AppColors.divider,
                ),
              NavRow(
                key: Key('more-$id'),
                title: label,
                sub: sub,
                icon: icon,
                color: Colors.transparent,
                onTap: () => context.go(
                  destById(id)?.branch != null ? '/$id' : '/more/$id',
                ),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

/// Title for screens under More, with a back arrow to More, unless the
/// screen is pinned to the tab bar (it is then a tab of its own).
class MoreTitle extends ConsumerWidget {
  const MoreTitle(
    this.text, {
    super.key,
    this.trailing,
    this.backTo = '/more',
    this.backTooltip = 'Back to More',
  });
  final String text;
  final Widget? trailing;
  final String backTo;
  final String backTooltip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isPinnedScreen(context, ref)) {
      return ScreenTitle(text, trailing: trailing);
    }
    return SubScreenTitle(
      text,
      backTooltip: backTooltip,
      onBack: () => context.go(backTo),
    );
  }
}

/// Whether the screen at the current location has its own tab.
bool isPinnedScreen(BuildContext context, WidgetRef ref) {
  final path = GoRouterState.of(context).uri.path;
  return pinnedDests(settingsOf(ref).raw['tabBar'])
      .any((d) => d.branch == null && d.route == path);
}
