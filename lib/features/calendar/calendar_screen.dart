import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/providers.dart';
import '../../data/prayer/prayer.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/day_key.dart';
import '../../core/moods.dart';
import '../../data/db/database.dart' show gratitudeLines;
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../more/more_screen.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  int monthOffset = 0;

  @override
  void initState() {
    super.initState();
    // Opened on a day from another month (e.g. the mood week strip early in
    // a month): show that day's month.
    final t = parseDayKey(dayKey(ref.read(clockProvider).now()));
    final s = parseDayKey(ref.read(selectedDayProvider));
    monthOffset = (s.year - t.year) * 12 + s.month - t.month;
  }

  @override
  Widget build(BuildContext context) {
    final today = watchToday(ref);
    final t = parseDayKey(today);
    final month = DateTime(t.year, t.month + monthOffset, 1);
    final sel = ref.watch(selectedDayProvider);
    final moods = ref.watch(moodsProvider).value ?? const {};
    final journals = ref.watch(journalsProvider).value ?? const {};
    final prayers = ref.watch(prayerLogsProvider).value ?? const {};
    final habits = ref.watch(habitsProvider).value ?? const [];
    final done = ref.watch(completionsProvider).value ?? const {};
    final paused = ref.watch(excusedDaysProvider).value ?? const <String>{};
    final acts =
        (ref.watch(activitiesProvider).value ?? const [])
            .where((a) => a.dayKey == sel)
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));

    final lead = (month.weekday + 6) % 7; // Monday first
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final selMood = moods[sel];
    final selJournal = journals[sel];
    final selPrayers = prayers[sel] ?? const <String>{};
    final selHabits = habits
        .where((h) => done[h.id]?.contains(sel) ?? false)
        .map((h) => h.name)
        .toList();

    return ScreenBody(
      children: [
        if (!isPinnedScreen(context, ref))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
              key: const Key('calendar-back'),
              tooltip: tr('Back'),
              icon: const BackButtonIcon(),
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/more'),
            ),
          ),
        ScreenTitle(
          DateFormat('MMMM y').format(month),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(
                icon: Icons.chevron_left,
                label: tr('Previous month'),
                onPressed: () => setState(() => monthOffset--),
              ),
              const SizedBox(width: 8),
              RoundIconButton(
                icon: Icons.chevron_right,
                label: tr('Next month'),
                onPressed: monthOffset < 0
                    ? () => setState(() => monthOffset++)
                    : null,
              ),
            ],
          ),
        ),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          childAspectRatio: 0.85,
          children: [
            for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Center(
                child: ExcludeSemantics(child: Text(d, style: meta(size: 11))),
              ),
            for (var i = 0; i < lead; i++) const SizedBox.shrink(),
            for (var d = 1; d <= daysInMonth; d++)
              _DayCell(
                day: dayKey(DateTime(month.year, month.month, d, 12)),
                number: d,
                today: today,
                selected: sel,
                mood: moods[dayKey(DateTime(month.year, month.month, d, 12))],
                hasJournal: journals.containsKey(
                  dayKey(DateTime(month.year, month.month, d, 12)),
                ),
                prayers:
                    prayers[dayKey(DateTime(month.year, month.month, d, 12))]
                        ?.length ??
                    0,
                paused: paused.contains(
                  dayKey(DateTime(month.year, month.month, d, 12)),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            _LegendItem(
              mark: _mark(8, 8, AppColors.moods[3], circle: true),
              label: 'mood',
            ),
            _LegendItem(
              mark: _mark(5, 5, AppColors.text, circle: true),
              label: 'journal',
            ),
            _LegendItem(
              mark: _mark(10, 4, AppColors.sage600),
              label: 'prayers logged',
            ),
            if (paused.isNotEmpty)
              _LegendItem(mark: _pausedMark(), label: 'paused'),
          ],
        ),
        NCard(
          gap: 10,
          children: [
            Row(
              children: [
                Expanded(
                  child: CardTitle(
                    DateFormat('EEE d MMMM').format(parseDayKey(sel)),
                  ),
                ),
                if (selMood == null)
                  Tr('No mood', style: meta(size: 13))
                else
                  Tag(moodLabel(selMood), sage: true),
              ],
            ),
            if (paused.contains(sel))
              Row(
                key: const Key('calendar-paused'),
                children: [
                  _pausedMark(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tr(
                      'Paused day · left out of counts',
                      style: meta(size: 13),
                    ),
                  ),
                ],
              ),
            Tr('Journal', style: meta()),
            Text(
              selJournal == null
                  ? 'No entry for this day.'
                  : ref.watch(journalLockedProvider)
                  ? 'Entry written · journal is locked'
                  : '${selJournal.title.isEmpty ? '' : '${selJournal.title} — '}${selJournal.body}',
              style: const TextStyle(fontSize: 14),
            ),
            if (selJournal != null &&
                !ref.watch(journalLockedProvider) &&
                gratitudeLines(selJournal).any((g) => g.isNotEmpty)) ...[
              Tr('Grateful for', style: meta()),
              for (final (i, g) in gratitudeLines(selJournal).indexed)
                if (g.isNotEmpty)
                  Row(
                    key: Key('calendar-gratitude-$i'),
                    children: [
                      NumberBadge(i + 1),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(g, style: const TextStyle(fontSize: 14)),
                      ),
                    ],
                  ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => openJournal(context, ref, sel),
                child: const Tr('Open journal'),
              ),
            ),
            Tr('Prayers logged', style: meta()),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (selPrayers.isEmpty) Tr('None', style: meta(size: 14)),
                for (final p in fivePrayers)
                  if (selPrayers.contains(p.name))
                    Tag(prayerLabels[p]!, sage: true),
              ],
            ),
            Tr('Habits completed', style: meta()),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (selHabits.isEmpty) Tr('None', style: meta(size: 14)),
                for (final h in selHabits) Tag(h, sage: true),
              ],
            ),
            Tr('Activities', style: meta()),
            if (acts.isEmpty) Tr('None logged', style: meta(size: 14)),
            for (final a in acts)
              Tr(
                '{0}  {1} · {2} min',
                args: [a.startTime, a.title, a.durationMinutes],
                style: const TextStyle(fontSize: 14),
              ),
          ],
        ),
      ],
    );
  }
}

/// The quiet ring under a paused day.
Widget _pausedMark() => Container(
  width: 8,
  height: 8,
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    border: Border.all(color: AppColors.neutral500, width: 1.5),
  ),
);

/// A small mark drawn like the ones in the day cells.
Widget _mark(double w, double h, Color color, {bool circle = false}) =>
    Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: color,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(2),
      ),
    );

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.mark, required this.label});
  final Widget mark;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      mark,
      const SizedBox(width: 6),
      Tr(label, style: meta(size: 11)),
    ],
  );
}

class _DayCell extends ConsumerWidget {
  const _DayCell({
    required this.day,
    required this.number,
    required this.today,
    required this.selected,
    required this.mood,
    required this.hasJournal,
    required this.prayers,
    this.paused = false,
  });

  final String day;
  final int number;
  final String today;
  final String selected;
  final int? mood;
  final bool hasJournal;
  final int prayers;
  final bool paused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final future = day.compareTo(today) > 0;
    final isToday = day == today;
    final label = [
      DateFormat('EEEE d MMMM').format(parseDayKey(day)),
      if (mood != null) 'mood ${moodLabel(mood!)}',
      if (hasJournal) 'has journal',
      if (prayers > 0) '$prayers of 5 prayers logged',
      if (paused) tr('paused'),
    ].join(', ');
    return Semantics(
      container: true,
      button: !future,
      selected: day == selected,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: future ? 0.4 : 1,
        child: Material(
          color: day == selected ? AppColors.sage200 : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: isToday
                ? BorderSide(color: AppColors.sage600, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: future
                ? null
                : () => ref.read(selectedDayProvider.notifier).set(day),
            // Day numbers shrink to fit the cell at very large text sizes.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 8,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _dot(
                          8,
                          mood == null
                              ? Colors.transparent
                              : AppColors.moods[mood!],
                        ),
                        const SizedBox(width: 3),
                        _dot(
                          4,
                          hasJournal ? AppColors.text : Colors.transparent,
                        ),
                        if (paused) ...[
                          const SizedBox(width: 3),
                          _pausedMark(),
                        ],
                        const SizedBox(width: 3),
                        // A small sage bar that grows with prayers logged.
                        Container(
                          width: prayers == 0 ? 0 : 2.0 + prayers * 1.6,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.sage600,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dot(double size, Color color) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
