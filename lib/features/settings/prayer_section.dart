import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/prayer/prayer.dart';
import '../../data/reminders.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

class PrayerSection extends ConsumerStatefulWidget {
  const PrayerSection({super.key});

  @override
  ConsumerState<PrayerSection> createState() => _PrayerSectionState();
}

class _PrayerSectionState extends ConsumerState<PrayerSection> {
  String? _note;

  /// Whether Android lets Nurday fire alerts at the exact minute; null until
  /// checked.
  bool? _exact;

  /// Whether Nurday is exempt from battery optimisation; null if unknown.
  bool? _unrestricted;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _checkExact();
    // The "Alarms & reminders" and battery pages are separate Android
    // screens; re-check when the user comes back from them.
    _life = AppLifecycleListener(onResume: _checkExact);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _checkExact() async {
    final ok = await ref.read(reminderSchedulerProvider).canExact();
    final free = await ref.read(batteryHelperProvider).unrestricted();
    if (mounted) {
      setState(() {
        _exact = ok;
        _unrestricted = free;
      });
    }
  }

  Future<void> _adjust(PrayerName p, int by) async {
    final m = (settingsOf(ref).prayerAdjust(p) + by).clamp(-30, 30);
    await ref.putSetting('adjust_${p.name}', '$m');
  }

  @override
  Widget build(BuildContext context) {
    final s = settingsOf(ref);
    final method = ref.watch(prayerMethodProvider);
    final main = NCard(
      gap: 10,
      children: [
        SettingPicker<PrayerMethod>(
          // The suggested method can change with the city.
          key: ValueKey(method),
          label: tr('Calculation method'),
          value: method,
          options: {for (final m in PrayerMethod.values) m: m.label},
          onChanged: (m) => ref.putSetting('prayerMethod', m.name),
        ),
        if (method == PrayerMethod.morocco)
          const Note(
            'Times are calculated, so they may differ by a few minutes from '
            "the Ministry's timetable. Use the adjustments below to match "
            'your local mosque.',
          ),
        SettingPicker<AsrMadhab>(
          label: tr('Asr'),
          value: s.madhab,
          options: {for (final m in AsrMadhab.values) m: m.label},
          onChanged: (m) => ref.putSetting(
            'madhab',
            m == AsrMadhab.hanafi ? 'hanafi' : 'shafi',
          ),
        ),
        SettingPicker<HighLatitude>(
          label: tr('High latitude rule (far north or south)'),
          value: s.highLatitude,
          options: {for (final h in HighLatitude.values) h: h.label},
          onChanged: (h) => ref.putSetting('highLatitude', h.name),
        ),
        SettingSwitch(
          switchKey: const Key('prayer-alerts-switch'),
          title: tr('Prayer time notifications'),
          value: s.prayerAlerts,
          onChanged: (on) async {
            final note = await ref.setNotifying(
              'prayerAlerts',
              on,
              'prayer alerts',
            );
            if (mounted) setState(() => _note = note);
          },
        ),
        if (_note != null) Note(_note!, warn: true),
        if (s.prayerAlerts && _exact == false) ...[
          const Note(
            'Android may delay alerts by a few minutes. '
            'Allow "Alarms & reminders" for alerts on the exact minute.',
            warn: true,
          ),
          OutlinedButton(
            key: const Key('allow-exact'),
            onPressed: () async {
              await ref.read(reminderSchedulerProvider).requestExact();
              await _checkExact();
            },
            child: const Tr('Allow on-time alerts'),
          ),
        ],
        if (s.prayerAlerts) ...[
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('prayer-sounds'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsetsDirectional.only(bottom: 4),
              title: const Tr('Sound for each prayer'),
              subtitle: Text(_soundSummary(s), style: meta()),
              children: [
                for (final p in fivePrayers)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SettingPicker<PrayerAlert>(
                      key: Key('alert-${p.name}'),
                      label: prayerLabels[p]!,
                      value: s.prayerAlert(p),
                      options: {for (final a in PrayerAlert.values) a: a.label},
                      onChanged: (a) =>
                          ref.putSetting('alert_${p.name}', a.name),
                    ),
                  ),
              ],
            ),
          ),
          const Note(
            'Adhan sound uses your phone\'s alarm sound at alarm volume and '
            'repeats until you tap Stop, for up to 4 minutes.',
          ),
          SettingPicker<int>(
            key: const Key('prayer-before'),
            label: tr('Reminder before each prayer'),
            value: s.prayerBefore,
            options: {
              for (final m in prayerBeforeOptions)
                m: m == 0 ? tr('Off') : tr('{0} minutes before', [m]),
            },
            onChanged: (m) => ref.putSetting('prayerBefore', '$m'),
          ),
          OutlinedButton(
            key: const Key('test-notification'),
            onPressed: () async {
              await ref.read(reminderSchedulerProvider).test();
              if (mounted) {
                setState(() => _note = 'Test notification sent.');
              }
            },
            child: const Tr('Send a test notification'),
          ),
          OutlinedButton(
            key: const Key('test-adhan'),
            onPressed: () async {
              await ref.read(reminderSchedulerProvider).testAdhan();
              if (mounted) {
                setState(
                  () => _note =
                      'The adhan alert is sounding. Tap Stop on '
                      'the notification to end it.',
                );
              }
            },
            child: const Tr('Test the adhan'),
          ),
        ],
        SettingPicker<int>(
          key: const Key('hijri-offset'),
          label: tr('Hijri date'),
          value: s.hijriOffset,
          options: const {
            -2: '2 days earlier',
            -1: '1 day earlier',
            0: 'As calculated',
            1: '1 day later',
            2: '2 days later',
          },
          onChanged: (d) => ref.putSetting('hijriOffset', '$d'),
        ),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('prayer-adjust'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Tr('Adjust times to match your mosque'),
            children: [
              for (final p in PrayerName.values)
                _AdjustRow(
                  name: p,
                  minutes: s.prayerAdjust(p),
                  onChange: (by) => _adjust(p, by),
                ),
            ],
          ),
        ),
        const Note(
          'Times are calculated on this phone from your weather location.',
        ),
      ],
    );
    if (!s.prayerAlerts) return main;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        main,
        const SizedBox(height: 10),
        _BatteryCard(
          unrestricted: _unrestricted,
          onOpen: () async {
            final opened = await ref.read(batteryHelperProvider).openSettings();
            if (!opened && mounted) {
              setState(
                () => _note =
                    'Could not open battery settings. Find Nurday in '
                    'Android settings, then Battery.',
              );
            }
          },
        ),
      ],
    );
  }

  /// "Adhan for all", or which prayers use which sound.
  String _soundSummary(AppSettings s) {
    final styles = {for (final p in fivePrayers) s.prayerAlert(p)};
    if (styles.length == 1) {
      return tr('{0} for all prayers', [tr(styles.single.label)]);
    }
    return tr('Different for each prayer');
  }
}

/// Explains that some phones stop alerts to save battery, with a button to
/// Android's settings for Nurday.
class _BatteryCard extends StatelessWidget {
  const _BatteryCard({required this.unrestricted, required this.onOpen});
  final bool? unrestricted;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => NCard(
    key: const Key('battery-card'),
    color: AppColors.accent200,
    gap: 8,
    children: [
      Text(
        tr('If alerts are late or missing'),
        style: titleStyle(size: 16, color: AppColors.accent900),
      ),
      const Note(
        'Some phones stop alerts from apps they put to sleep to save '
        'battery. Let Nurday run without battery limits: in Battery, choose '
        'Unrestricted or Don\'t optimise.',
      ),
      if (unrestricted == true)
        const Note('Nurday already runs without battery limits.')
      else
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            key: const Key('open-battery'),
            onPressed: onOpen,
            child: const Tr('Open battery settings'),
          ),
        ),
    ],
  );
}

class _AdjustRow extends StatelessWidget {
  const _AdjustRow({
    required this.name,
    required this.minutes,
    required this.onChange,
  });
  final PrayerName name;
  final int minutes;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    final shown = minutes == 0
        ? 'On time'
        : '${minutes > 0 ? '+' : '−'}${minutes.abs()} min';
    return Row(
      children: [
        Expanded(child: Text(prayerLabels[name]!)),
        RoundIconButton(
          key: Key('adjust-minus-${name.name}'),
          icon: Icons.remove,
          label: tr('{0} one minute earlier', [prayerLabels[name]]),
          onPressed: minutes <= -30 ? null : () => onChange(-1),
        ),
        SizedBox(
          width: 72,
          child: Text(
            shown,
            key: Key('adjust-value-${name.name}'),
            textAlign: TextAlign.center,
            style: meta(),
          ),
        ),
        RoundIconButton(
          key: Key('adjust-plus-${name.name}'),
          icon: Icons.add,
          label: tr('{0} one minute later', [prayerLabels[name]]),
          onPressed: minutes >= 30 ? null : () => onChange(1),
        ),
      ],
    );
  }
}
