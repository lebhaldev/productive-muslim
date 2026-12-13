import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/day_key.dart';
import '../../core/practice.dart';
import '../../data/prayer/prayer.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../settings/settings_widgets.dart';

/// Calm cards for the first ten days of Dhul Hijjah, Jumu'ah and Ayyam
/// al-Bid, from the Hijri date with the user's offset. Dates and links only:
/// no rulings, virtues or texts. Each can be hidden until its next season,
/// and Settings → Content turns them all off.
class SeasonalCards extends ConsumerWidget {
  const SeasonalCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = settingsOf(ref);
    if (!s.seasonalCards) return const SizedBox.shrink();
    final today = watchToday(ref);
    final hidden = hiddenSeasons(s.raw['seasonHidden']);
    final cards = seasonalCards(
      today,
      offset: s.hijriOffset,
    ).where((c) => !hidden.contains(c.key)).toList();
    if (cards.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in cards.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          _SeasonCard(card: c, today: today),
        ],
      ],
    );
  }
}

String _date(String day) => DateFormat('EEE d MMM').format(parseDayKey(day));

class _SeasonCard extends ConsumerWidget {
  const _SeasonCard({required this.card, required this.today});
  final SeasonalCard card;
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(databaseProvider);
    final fasted = ref.watch(fastsProvider).value?[today] != null;
    final (String title, List<Widget> body) = switch (card.season) {
      Season.dhulHijjah => (
        tr('Dhul Hijjah · day {0} of 10', [card.day]),
        [
          _DateRow(label: 'Day of Arafah', day: card.dates[0]),
          _DateRow(label: 'Eid al-Adha', day: card.dates[1]),
        ],
      ),
      Season.jumuah => (tr("Today is Jumu'ah"), [_JumuahTime(today: today)]),
      Season.ayyamBid => (
        tr('Ayyam al-Bid'),
        [
          Text(
            tr('13th, 14th and 15th: {0}, {1}, {2}', [
              _date(card.dates[0]),
              _date(card.dates[1]),
              _date(card.dates[2]),
            ]),
            style: const TextStyle(fontSize: 14),
          ),
        ],
      ),
    };
    final name = card.season.name;
    return NCard(
      key: Key('season-$name'),
      color: AppColors.accent200,
      gap: 8,
      children: [
        Text(title, style: titleStyle(color: AppColors.accent900)),
        ...body,
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (card.fastDay)
              fasted
                  ? TextButton.icon(
                      key: Key('season-$name-unfast'),
                      onPressed: () => db.setFast(
                        today,
                        null,
                        ref.read(clockProvider).now(),
                      ),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Tr('Fast logged · Undo'),
                    )
                  : FilledButton(
                      key: Key('season-$name-fast'),
                      onPressed: () => db.setFast(
                        today,
                        'fast',
                        ref.read(clockProvider).now(),
                      ),
                      child: const Tr('Log a fast'),
                    ),
            TextButton(
              key: Key('season-$name-hide'),
              onPressed: () => ref.putSetting(
                'seasonHidden',
                hideSeason(settingsOf(ref).raw['seasonHidden'], card.key),
              ),
              child: Tr(
                card.season == Season.jumuah
                    ? 'Hide today'
                    : 'Hide for this season',
                style: const TextStyle(decoration: TextDecoration.underline),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({required this.label, required this.day});
  final String label;
  final String day;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Tr(label, style: meta(size: 13, color: AppColors.accent900)),
      ),
      Text(
        _date(day),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

class _JumuahTime extends ConsumerWidget {
  const _JumuahTime({required this.today});
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dhuhr = ref.watch(prayerDayProvider(today))?[PrayerName.dhuhr];
    if (dhuhr == null) {
      return const Note('Set your city in Settings to see the Dhuhr time.');
    }
    return Row(
      children: [
        Expanded(
          child: Tr('Dhuhr', style: meta(size: 13, color: AppColors.accent900)),
        ),
        Text(
          DateFormat('HH:mm').format(dhuhr),
          key: const Key('season-jumuah-dhuhr'),
          style: statStyle(22, color: AppColors.accent900),
        ),
      ],
    );
  }
}
