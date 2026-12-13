import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/day_key.dart';
import '../../core/moods.dart';
import '../../core/practice.dart';
import '../../data/db/database.dart' show gratitudeLines;
import '../../data/prayer/prayer.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../more/more_screen.dart';
import '../more/weekly_review.dart';
import '../settings/settings_widgets.dart';
import '../today/today_screen.dart' show MoodDot;

/// More → Night check-in: after Isha, confirm the day's prayers, tick the
/// habits left, pick a mood and write one gratitude line, all into the
/// existing logs and journal. On Fridays it ends with the week's counts.
class CheckinScreen extends ConsumerStatefulWidget {
  const CheckinScreen({super.key});

  @override
  ConsumerState<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends ConsumerState<CheckinScreen> {
  final _gratitude = TextEditingController();
  String? _loadedFor;
  bool _finished = false;

  @override
  void dispose() {
    _gratitude.dispose();
    super.dispose();
  }

  Future<void> _done(String today) async {
    final db = ref.read(databaseProvider);
    final now = ref.read(clockProvider).now();
    if (!ref.read(journalLockedProvider)) {
      final j = ref.read(journalsProvider).value?[today];
      final lines = gratitudeLines(j);
      final text = _gratitude.text.trim();
      final first = lines.isEmpty ? '' : lines.first;
      if (text != first) {
        final next = lines.isEmpty ? [text] : [text, ...lines.skip(1)];
        await db.saveJournal(
          today,
          j?.title ?? '',
          j?.body ?? '',
          now,
          gratitude: next,
        );
      }
    }
    await db.putSetting('checkinDone', today);
    if (!mounted) return;
    if (parseDayKey(today).weekday == DateTime.friday) {
      setState(() => _finished = true);
    } else {
      context.go('/today');
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = watchToday(ref);
    final settings = settingsOf(ref);
    final db = ref.read(databaseProvider);
    final journal = ref.watch(journalsProvider);
    final locked = ref.watch(journalLockedProvider);
    // Fill the line once the day's journal has loaded.
    if (_loadedFor != today && journal.hasValue) {
      _loadedFor = today;
      final lines = gratitudeLines(journal.value?[today]);
      _gratitude.text = lines.isEmpty ? '' : lines.first;
    }

    if (_finished) {
      return ScreenBody(
        gap: 16,
        children: [
          const MoreTitle('Night check-in'),
          Tr('Done for today', style: heading(22)),
          const WeeklyReviewCard(),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: const Key('checkin-back'),
              onPressed: () => context.go('/today'),
              child: const Tr('Back to Today'),
            ),
          ),
        ],
      );
    }

    final logged = ref.watch(prayerLogsProvider).value?[today] ?? const {};
    final habits = (ref.watch(habitsProvider).value ?? const []).where(
      (h) => !h.archived,
    );
    final done = ref.watch(completionsProvider).value ?? const {};
    final mood = ref.watch(moodsProvider).value?[today];
    final paused = (ref.watch(excusedDaysProvider).value ?? const <String>{})
        .contains(today);
    final now = ref.read(clockProvider).now();

    return ScreenBody(
      gap: 16,
      children: [
        const MoreTitle('Night check-in'),
        if (paused)
          const Note(
            'Today is paused, so nothing here counts against you. '
            'You can still check things off.',
          ),
        if (settings.showFaith)
          NCard(
            gap: 10,
            children: [
              const Kicker('Prayers today'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in fivePrayers)
                    FilterChip(
                      key: Key('checkin-prayer-${p.name}'),
                      label: Text(prayerLabels[p]!),
                      selected: logged.contains(p.name),
                      selectedColor: AppColors.sage300,
                      onSelected: (_) => db.togglePrayer(today, p.name, now),
                    ),
                ],
              ),
            ],
          ),
        if (habits.isNotEmpty)
          NCard(
            gap: 4,
            children: [
              const Kicker('Habits'),
              for (final h in habits)
                CheckboxListTile(
                  key: Key('checkin-habit-${h.id}'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: AppColors.sage600,
                  value: done[h.id]?.contains(today) ?? false,
                  title: Text(h.name, style: const TextStyle(fontSize: 15)),
                  onChanged: (_) => db.toggleCompletion(h.id, today),
                ),
            ],
          ),
        NCard(
          gap: 8,
          children: [
            const Kicker('Mood'),
            Row(
              children: [
                for (final m in MoodLevel.values)
                  Expanded(
                    child: MoodDot(
                      value: m.index,
                      selected: mood == m.index,
                      onTap: () => db.setMood(today, m.index, now),
                    ),
                  ),
              ],
            ),
          ],
        ),
        NCard(
          gap: 8,
          children: [
            const Kicker('One thing I am grateful for'),
            if (locked)
              const Note('Your journal is locked. Unlock it to write here.')
            else
              TextField(
                key: const Key('checkin-gratitude'),
                controller: _gratitude,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: tr('Today I am grateful for'),
                ),
              ),
          ],
        ),
        SettingSwitch(
          switchKey: const Key('checkin-reminder'),
          title: 'Remind me after Isha',
          subtitle: 'About 30 minutes after Isha',
          value: settings.checkinReminder,
          onChanged: (v) =>
              ref.setNotifying('checkinReminder', v, 'check-in reminders'),
        ),
        FilledButton(
          key: const Key('checkin-done'),
          onPressed: () => _done(today),
          child: const Tr('Done for today'),
        ),
      ],
    );
  }
}

/// On Today from Isha until midnight, until the check-in is done.
class CheckinCard extends ConsumerWidget {
  const CheckinCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = watchToday(ref);
    final now =
        ref.watch(minuteProvider).value ?? ref.read(clockProvider).now();
    final isha = ref.watch(prayerDayProvider(today))?[PrayerName.isha];
    if (settingsOf(ref).checkinDoneOn == today ||
        !inCheckinWindow(now, today, isha)) {
      return const SizedBox.shrink();
    }
    return NCard(
      key: const Key('checkin-card'),
      color: AppColors.sage200,
      gap: 8,
      children: [
        Tr('Night check-in', style: titleStyle(color: AppColors.sage900)),
        Tr(
          'Prayers, habits, mood and one line of gratitude.',
          style: meta(size: 13, color: AppColors.sage900),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: const Key('checkin-open'),
            onPressed: () => context.go('/more/checkin'),
            child: const Tr('Open check-in'),
          ),
        ),
      ],
    );
  }
}
