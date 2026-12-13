import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/practice.dart';
import '../../data/db/database.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../../widgets/motion.dart';
import '../more/more_screen.dart';
import '../settings/settings_widgets.dart';
import '../tasbih/tasbih_screen.dart';

/// A line of a routine resolved for display. Phrases come from the bundled
/// `assets/content/dhikr.json`, duas from the user's own list; the app adds
/// no text of its own.
typedef AdhkarLine = ({
  AdhkarItem item,
  String title,
  String? arabic,
  String? body,
  String? hadith,
  String? dhikrId,
});

/// The chosen lines of [items] that still exist (a deleted dua drops out).
List<AdhkarLine> resolveAdhkar(
  List<AdhkarItem> items,
  List<DhikrPhrase> phrases,
  List<Dua> duas, {
  required bool locked,
}) {
  final out = <AdhkarLine>[];
  for (final i in items) {
    final p = phrases.where((p) => i.ref == 'dhikr:${p.id}').firstOrNull;
    if (p != null) {
      out.add((
        item: i,
        title: p.translit,
        arabic: p.arabic,
        body: null,
        hadith: p.hadith,
        dhikrId: p.id,
      ));
      continue;
    }
    final d = duas.where((d) => i.ref == 'dua:${d.id}').firstOrNull;
    if (d != null) {
      out.add((
        item: i,
        title: tr('My dua'),
        arabic: null,
        body: locked ? null : d.body,
        hadith: null,
        dhikrId: null,
      ));
    }
  }
  return out;
}

List<AdhkarItem> _items(WidgetRef ref, AdhkarSlot slot) =>
    decodeAdhkar(settingsOf(ref).raw[slot.listKey]);

String _slotName(AdhkarSlot s) =>
    s == AdhkarSlot.morning ? tr('Morning') : tr('Evening');

/// More → Adhkar: the user's own morning and evening lists, built from the
/// Tasbih phrases and their duas, walked through with a tap counter.
class AdhkarScreen extends ConsumerStatefulWidget {
  const AdhkarScreen({super.key});

  @override
  ConsumerState<AdhkarScreen> createState() => _AdhkarScreenState();
}

class _AdhkarScreenState extends ConsumerState<AdhkarScreen> {
  AdhkarSlot? _editing;
  AdhkarSlot? _running;

  @override
  Widget build(BuildContext context) {
    final editing = _editing, running = _running;
    if (editing != null) {
      return _Editor(
        slot: editing,
        onDone: () => setState(() => _editing = null),
      );
    }
    if (running != null) {
      return _Routine(
        slot: running,
        onExit: () => setState(() => _running = null),
      );
    }
    return ScreenBody(
      gap: 16,
      children: [
        const MoreTitle('Morning and evening'),
        const Note(
          'Make your own lists from the Tasbih phrases and your duas, '
          'then count through them.',
        ),
        for (final slot in AdhkarSlot.values)
          _SlotCard(
            slot: slot,
            onStart: () => setState(() => _running = slot),
            onEdit: () => setState(() => _editing = slot),
          ),
      ],
    );
  }
}

class _SlotCard extends ConsumerWidget {
  const _SlotCard({
    required this.slot,
    required this.onStart,
    required this.onEdit,
  });
  final AdhkarSlot slot;
  final VoidCallback onStart;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = settingsOf(ref);
    final items = _items(ref, slot);
    final done = s.raw[slot.doneKey] == watchToday(ref);
    final reminder = AdhkarReminder.parse(s.raw[slot.reminderKey]);
    final prayer = slot == AdhkarSlot.morning ? 'After Fajr' : 'After Asr';
    return NCard(
      key: Key('adhkar-card-${slot.name}'),
      gap: 10,
      children: [
        Row(
          children: [
            Expanded(child: CardTitle(_slotName(slot))),
            if (done) Tag(tr('Done today'), sage: true),
          ],
        ),
        Text(
          items.isEmpty
              ? tr('Nothing chosen yet')
              : tr('{0} lines', [items.length]),
          style: meta(size: 13),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            FilledButton(
              key: Key('adhkar-start-${slot.name}'),
              onPressed: items.isEmpty ? null : onStart,
              child: const Tr('Start'),
            ),
            OutlinedButton(
              key: Key('adhkar-edit-${slot.name}'),
              onPressed: onEdit,
              child: const Tr('Choose phrases'),
            ),
          ],
        ),
        Tr('Reminder', style: meta()),
        SettingChoice<String>(
          key: Key('adhkar-reminder-${slot.name}'),
          expand: true,
          value: switch (reminder) {
            ReminderOff() => 'off',
            AfterPrayer() => 'prayer',
            AtTime() => 'time',
          },
          options: {'off': 'Off', 'prayer': prayer, 'time': 'Set time'},
          onChanged: (v) => _setReminder(context, ref, v, reminder),
        ),
        if (reminder case AtTime(:final time))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: Key('adhkar-time-${slot.name}'),
              onPressed: () => _setReminder(context, ref, 'time', reminder),
              child: Text(tr('At {0}', [time])),
            ),
          ),
        if (reminder is AfterPrayer &&
            ref.watch(prayerLocationProvider) == null)
          const Note('Set your city in Settings to get prayer-time reminders.'),
      ],
    );
  }

  Future<void> _setReminder(
    BuildContext context,
    WidgetRef ref,
    String choice,
    AdhkarReminder current,
  ) async {
    String value = choice;
    if (choice == 'time') {
      final picked = await showTimePicker(
        context: context,
        initialTime: current is AtTime
            ? parseHhmm(current.time)
            : TimeOfDay(hour: slot == AdhkarSlot.morning ? 7 : 17, minute: 0),
      );
      if (picked == null) return;
      value = hhmm(picked);
    }
    if (value != 'off' &&
        !await ref.read(reminderSchedulerProvider).requestPermission()) {
      value = 'off';
    }
    await ref.putSetting(slot.reminderKey, value);
  }
}

/// Picks which phrases and duas go into a list, and how many times each.
class _Editor extends ConsumerWidget {
  const _Editor({required this.slot, required this.onDone});
  final AdhkarSlot slot;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _items(ref, slot);
    final phrases = ref.watch(dhikrPhrasesProvider).value ?? const [];
    final duas = ref.watch(duasProvider).value ?? const <Dua>[];
    final locked = ref.watch(journalLockedProvider);
    Future<void> save(List<AdhkarItem> next) =>
        ref.putSetting(slot.listKey, encodeAdhkar(next));
    void toggle(String r) {
      final has = items.any((i) => i.ref == r);
      save(
        has
            ? items.where((i) => i.ref != r).toList()
            : [...items, (ref: r, count: r.startsWith('dua:') ? 1 : 33)],
      );
    }

    void setCount(String r, int n) =>
        save([for (final i in items) i.ref == r ? (ref: r, count: n) : i]);

    Widget row(String r, String title, {String? sub}) {
      final item = items.where((i) => i.ref == r).firstOrNull;
      return _PickRow(
        key: Key('adhkar-pick-$r'),
        title: title,
        sub: sub,
        selected: item != null,
        count: item?.count,
        onToggle: () => toggle(r),
        onCount: (n) => setCount(r, n),
      );
    }

    return ScreenBody(
      gap: 12,
      children: [
        SubScreenTitle(
          slot == AdhkarSlot.morning ? 'Morning list' : 'Evening list',
          backTooltip: 'Back',
          onBack: onDone,
        ),
        const Kicker('Tasbih phrases'),
        for (final p in phrases) row('dhikr:${p.id}', p.translit),
        const Kicker('My duas'),
        if (locked)
          const Note('Duas are locked. Unlock them on the Duas screen.')
        else if (duas.isEmpty)
          const Note('Duas you write on the Duas screen can be added here.')
        else
          for (final d in duas)
            row(
              'dua:${d.id}',
              d.body,
              sub: d.answeredAt == null ? null : tr('Answered'),
            ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: const Key('adhkar-edit-done'),
            onPressed: onDone,
            child: const Tr('Done'),
          ),
        ),
      ],
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    super.key,
    required this.title,
    required this.selected,
    required this.count,
    required this.onToggle,
    required this.onCount,
    this.sub,
  });
  final String title;
  final String? sub;
  final bool selected;
  final int? count;
  final VoidCallback onToggle;
  final ValueChanged<int> onCount;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.sage200 : AppColors.surface,
    borderRadius: BorderRadius.circular(AppRadii.md),
    child: Row(
      children: [
        Expanded(
          child: CheckboxListTile(
            value: selected,
            onChanged: (_) => onToggle(),
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: AppColors.sage600,
            title: Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15),
            ),
            subtitle: sub == null ? null : Text(sub!, style: meta()),
          ),
        ),
        if (count != null)
          PopupMenuButton<int>(
            tooltip: tr('Times to say {0}', [title]),
            initialValue: count,
            onSelected: onCount,
            itemBuilder: (_) => [
              for (final n in adhkarCounts)
                PopupMenuItem(value: n, child: Text('×$n')),
            ],
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 14, start: 4),
              child: Text(
                '×$count',
                style: titleStyle(size: 15, color: AppColors.sage900),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Walks through a list, one line at a time, with the Tasbih tap counter.
/// Phrase counts also go into the day's Tasbih totals.
class _Routine extends ConsumerStatefulWidget {
  const _Routine({required this.slot, required this.onExit});
  final AdhkarSlot slot;
  final VoidCallback onExit;

  @override
  ConsumerState<_Routine> createState() => _RoutineState();
}

class _RoutineState extends ConsumerState<_Routine> {
  int _index = 0;
  int _count = 0;
  bool _finished = false;

  Future<void> _tap(AdhkarLine line, int total) async {
    final target = line.item.count;
    final n = _count + 1;
    dhikrHaptic(n, target);
    if (line.dhikrId != null) {
      await ref
          .read(databaseProvider)
          .addDhikr(watchToday(ref), line.dhikrId!, 1);
    }
    if (!mounted) return;
    if (n >= target) {
      await _next(total);
    } else {
      setState(() => _count = n);
    }
  }

  Future<void> _undo(AdhkarLine line) async {
    if (_count == 0) return;
    if (line.dhikrId != null) {
      await ref
          .read(databaseProvider)
          .addDhikr(watchToday(ref), line.dhikrId!, -1);
    }
    if (mounted) setState(() => _count--);
  }

  Future<void> _next(int total) async {
    if (_index + 1 >= total) {
      await ref.putSetting(widget.slot.doneKey, watchToday(ref));
      if (mounted) setState(() => _finished = true);
      return;
    }
    setState(() {
      _index++;
      _count = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = resolveAdhkar(
      _items(ref, widget.slot),
      ref.watch(dhikrPhrasesProvider).value ?? const [],
      ref.watch(duasProvider).value ?? const [],
      locked: ref.watch(journalLockedProvider),
    );
    final title = widget.slot == AdhkarSlot.morning
        ? 'Morning adhkar'
        : 'Evening adhkar';
    final header = SubScreenTitle(
      title,
      backTooltip: 'Back',
      onBack: widget.onExit,
    );
    if (_finished || lines.isEmpty) {
      return ScreenBody(
        children: [
          header,
          NCard(
            key: const Key('adhkar-finished'),
            color: AppColors.sage200,
            gap: 10,
            children: [
              Tr(
                lines.isEmpty ? 'Nothing chosen yet' : 'List finished',
                style: titleStyle(color: AppColors.sage900),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton(
                  key: const Key('adhkar-back'),
                  onPressed: widget.onExit,
                  child: const Tr('Back'),
                ),
              ),
            ],
          ),
        ],
      );
    }
    final line = lines[_index.clamp(0, lines.length - 1)];
    final target = line.item.count;
    return ScreenBody(
      children: [
        header,
        Tr(
          'Line {0} of {1}',
          args: [_index + 1, lines.length],
          key: const Key('adhkar-progress'),
          textAlign: TextAlign.center,
          style: meta(size: 13),
        ),
        if (line.arabic != null) ArabicBlock(line.arabic!, size: 32),
        if (line.body != null)
          Text(
            line.body!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, height: 1.5),
          )
        else if (line.dhikrId == null)
          const Note('Duas are locked. Unlock them on the Duas screen.'),
        Text(line.title, textAlign: TextAlign.center, style: meta(size: 14)),
        Center(
          child: Semantics(
            button: true,
            label: tr('Count {0}, {1} of {2}', [line.title, _count, target]),
            excludeSemantics: true,
            child: GestureDetector(
              key: const Key('adhkar-tap'),
              onTap: () => _tap(line, lines.length),
              child: SizedBox(
                width: 210,
                height: 210,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: _count / target),
                        duration: motion(context, Motion.quick),
                        builder: (_, v, _) => CircularProgressIndicator(
                          value: v,
                          strokeWidth: 10,
                          color: AppColors.sage600,
                          backgroundColor: AppColors.neutral200,
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$_count', style: statStyle(56)),
                        Text('/ $target', style: meta(size: 14)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              key: const Key('adhkar-undo'),
              onPressed: _count == 0 ? null : () => _undo(line),
              icon: const Icon(Icons.remove, size: 18),
              label: const Tr('Undo one'),
            ),
            TextButton(
              key: const Key('adhkar-next'),
              onPressed: () => _next(lines.length),
              child: Tr(_index + 1 >= lines.length ? 'Finish' : 'Next'),
            ),
          ],
        ),
        if (line.hadith != null) RelatedHadith(id: line.hadith!),
      ],
    );
  }
}
