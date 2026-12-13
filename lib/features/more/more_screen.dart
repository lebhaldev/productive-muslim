import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../widgets/common.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  // Prayer times has its own tab; Qibla opens from there.
  static const _practice = [
    (
      'quran',
      'Quran reading',
      'Pages read and your khatm',
      Icons.menu_book_outlined,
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

  @override
  Widget build(BuildContext context) {
    return ScreenBody(
      gap: 20,
      children: [
        const ScreenTitle('More'),
        _Group(kicker: 'Daily practice', rows: _practice),
        _Group(kicker: 'Your records', rows: _records),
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
                onTap: () => context.go('/more/$id'),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

/// Title for screens under More, with a back arrow to More.
class MoreTitle extends StatelessWidget {
  const MoreTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => SubScreenTitle(
    text,
    backTooltip: 'Back to More',
    onBack: () => context.go('/more'),
  );
}
