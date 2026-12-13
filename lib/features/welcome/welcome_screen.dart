import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/nav_tabs.dart';
import '../../app/providers.dart';
import '../../app/router.dart' show TabBarRow;
import '../../app/theme.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../../widgets/motion.dart';
import '../settings/appearance_section.dart';
import '../settings/theme_gallery.dart';
import '../settings/location_section.dart';
import '../settings/settings_widgets.dart';
import '../settings/tabs_section.dart';
import '../../data/prayer/prayer.dart';

/// Starter habits offered on first run, in this order.
const starterHabits = [
  "Read Qur'an",
  'Morning adhkar',
  'Evening adhkar',
  'Gratitude note',
  'Call family',
  'Walk',
];

enum _Step { language, look, location, prayer, habits, tabs, privacy, colours }

/// First run: language, light or dark, location, prayer reminders, starter
/// habits, the tab bar, privacy promise.
/// Every step can be skipped; finishing or skipping the last one never shows
/// them again. Colours live in Settings (the colour step is only shown to
/// phones set up before it existed).
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key, this.themeOnly = false});

  /// Only the colour step, for phones set up before it existed.
  final bool themeOnly;

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  int _index = 0;
  final _picked = <String>{};
  bool _busy = false;

  List<_Step> get _steps => widget.themeOnly
      ? const [_Step.colours]
      : const [
          _Step.language,
          _Step.look,
          _Step.location,
          _Step.prayer,
          _Step.habits,
          _Step.tabs,
          _Step.privacy,
        ];
  _Step get _step => _steps[_index];
  bool get _isLast => _index == _steps.length - 1;

  Future<void> _next() async {
    if (_busy) return;
    _busy = true;
    try {
      if (_step == _Step.habits && _picked.isNotEmpty) {
        final db = ref.read(databaseProvider);
        // Saved in the interface language, as the user read them.
        for (final h in starterHabits.where(_picked.contains)) {
          await db.addHabit(tr(h));
        }
        _picked.clear();
      }
      await _advance();
    } finally {
      _busy = false;
    }
  }

  Future<void> _advance() async {
    if (_isLast) return _finish();
    setState(() {
      _picked.clear();
      _index++;
    });
  }

  Future<void> _finish() async {
    final db = ref.read(databaseProvider);
    await db.putSetting('themePicked2', 'true');
    await db.putSetting('onboarded', 'true');
    if (mounted) context.go('/today');
  }

  @override
  Widget build(BuildContext context) {
    final (title, sub) = switch (_step) {
      _Step.language => (
        'Choose your language',
        'Nurday will speak this language. You can change it anytime in Settings.',
      ),
      _Step.look => (
        'Light or dark?',
        'Tap one and Nurday changes at once. You can change it anytime in Settings.',
      ),
      _Step.tabs => (
        'Your tab bar',
        'Pin what you use most and drag to set the order. You can change it anytime in Settings.',
      ),
      _Step.location => (
        'Where are you?',
        'For prayer times and weather. Stays on this phone.',
      ),
      _Step.prayer => (
        'Never miss the time',
        'A gentle notification when each prayer starts. You can change this anytime in Settings.',
      ),
      _Step.habits => (
        'Pick a few habits',
        'Start small. You can change these anytime.',
      ),
      _Step.colours => (
        'Pick your colours',
        'Choose a look you like. Tap one and watch Nurday change.',
      ),
      _Step.privacy => (
        'Your data stays on this phone.',
        'No account, no ads.',
      ),
    };
    final action = switch (_step) {
      _ when widget.themeOnly => tr('Done'),
      _Step.habits when _picked.isNotEmpty =>
        _picked.length == 1
            ? tr('Add 1 habit')
            : tr('Add {0} habits', [_picked.length]),
      _Step.privacy => tr('Start my day'),
      _ => tr('Continue'),
    };
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 8, 0),
              child: Row(
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    AnimatedContainer(
                      duration: motion(context, Motion.quick),
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      width: i == _index ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i <= _index
                            ? AppColors.sage600
                            : AppColors.neutral300,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                    ),
                  const SizedBox(width: 4),
                  if (_steps.length > 1)
                    Flexible(
                      child: Tr(
                        'Step {0} of {1}',
                        args: [_index + 1, _steps.length],
                        style: meta(size: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    key: const Key('welcome-skip'),
                    onPressed: _advance,
                    child: const Tr('Skip'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ScreenBody(
                key: ValueKey(_step),
                gap: 16,
                children: [
                  if (_step == _Step.privacy)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppColors.sage200,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.smartphone_outlined,
                          size: 34,
                          color: AppColors.sage900,
                        ),
                      ),
                    ),
                  Semantics(
                    header: true,
                    child: Text(tr(title), style: heading(26)),
                  ),
                  Text(tr(sub), style: meta(size: 14)),
                  if (_step == _Step.colours) ...[
                    const LiveThemePreview(),
                    const ThemePicker(),
                  ],
                  if (_step == _Step.language) const LanguageChoices(),
                  if (_step == _Step.look) const LookChoices(),
                  if (_step == _Step.tabs) const TabsSection(),
                  if (_step == _Step.location) const LocationSection(),
                  if (_step == _Step.prayer) const _PrayerStep(),
                  if (_step == _Step.habits)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final h in starterHabits)
                          FilterChip(
                            key: Key('starter-$h'),
                            label: Text(tr(h)),
                            selected: _picked.contains(h),
                            onSelected: (on) => setState(
                              () => on ? _picked.add(h) : _picked.remove(h),
                            ),
                          ),
                      ],
                    ),
                  if (_step == _Step.privacy)
                    const NCard(
                      gap: 8,
                      children: [
                        Tr(
                          'Habits, moods, journal, duas and prayer logs are kept only on this phone.',
                          style: TextStyle(fontSize: 15, height: 1.5),
                        ),
                        Tr(
                          'They leave it only if you export a backup or turn on Google Drive backup in Settings.',
                          style: TextStyle(fontSize: 15, height: 1.5),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            // Stays in view while the list above scrolls, like the real bar.
            if (_step == _Step.tabs)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: TabBarPreview(),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('welcome-next'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: _next,
                  child: Text(action),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// First-run prayer step: method, Asr and the prayer-time notifications,
/// asked here so Android's permission prompt comes with its reason.
class _PrayerStep extends ConsumerStatefulWidget {
  const _PrayerStep();

  @override
  ConsumerState<_PrayerStep> createState() => _PrayerStepState();
}

class _PrayerStepState extends ConsumerState<_PrayerStep> {
  String? _note;
  bool? _exact;

  @override
  void initState() {
    super.initState();
    _checkExact();
  }

  Future<void> _checkExact() async {
    final ok = await ref.read(reminderSchedulerProvider).canExact();
    if (mounted) setState(() => _exact = ok);
  }

  @override
  Widget build(BuildContext context) {
    final s = settingsOf(ref);
    final method = ref.watch(prayerMethodProvider);
    return NCard(
      gap: 10,
      children: [
        SettingSwitch(
          switchKey: const Key('welcome-prayer-alerts'),
          title: tr('Notify me at prayer times'),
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
        if (s.prayerAlerts && _exact == false)
          OutlinedButton(
            key: const Key('welcome-allow-exact'),
            onPressed: () async {
              await ref.read(reminderSchedulerProvider).requestExact();
              await _checkExact();
            },
            child: const Tr('Allow on-time alerts'),
          ),
        SettingPicker<PrayerMethod>(
          key: ValueKey(method),
          label: tr('Calculation method'),
          value: method,
          options: {for (final m in PrayerMethod.values) m: m.label},
          onChanged: (m) => ref.putSetting('prayerMethod', m.name),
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
      ],
    );
  }
}

/// The interface languages as tappable rows, each in its own script. Picking
/// one switches Nurday at once (right to left for Arabic and Urdu). The
/// phone's language, when offered, comes first.
class LanguageChoices extends ConsumerWidget {
  const LanguageChoices({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = Localizations.localeOf(context).languageCode;
    final phone =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final langs = AppLanguage.values.where((l) => l.code != null).toList()
      ..sort((a, b) => (b.code == phone ? 1 : 0) - (a.code == phone ? 1 : 0));
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, lang) in langs.indexed) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, color: AppColors.divider),
            _LanguageRow(
              lang: lang,
              selected: lang.code == current,
              onTap: () => ref.putSetting('language', lang.name),
            ),
          ],
        ],
      ),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    required this.lang,
    required this.selected,
    required this.onTap,
  });
  final AppLanguage lang;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rtl = isArabicScript(lang.code);
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        key: Key('language-${lang.name}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  // Each name in its own direction and a face that has its
                  // letters, whatever the current language.
                  child: Text(
                    lang.nativeName,
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    textAlign: TextAlign.start,
                    style: TextStyle(
                      fontFamily: rtl ? AppFonts.arabicUi : null,
                      fontSize: 17,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: selected ? 1 : 0,
                  child: Icon(Icons.check_circle, color: AppColors.accent700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// First-run choice between the phone's own setting, light and dark, drawn
/// as small phones in the current colours. Picking one applies it at once.
class LookChoices extends ConsumerWidget {
  const LookChoices({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = settingsOf(ref);
    final phone = MediaQuery.platformBrightnessOf(context);
    final mode = s.colorTheme.alwaysDark ? ThemeMode.dark : s.themeMode;
    final options = [
      (ThemeMode.system, tr('Like my phone'), phone),
      (ThemeMode.light, tr('Light'), Brightness.light),
      (ThemeMode.dark, tr('Dark'), Brightness.dark),
    ];
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 16,
      children: [
        for (final (m, label, b) in options)
          ThemeCard(
            tapKey: Key('look-${m.name}'),
            theme: s.colorTheme,
            brightness: b,
            label: label,
            selected: mode == m,
            onTap: () async {
              // Night is always dark, so a light pick moves to the default
              // colours.
              if (m != ThemeMode.dark && s.colorTheme.alwaysDark) {
                await ref.putSetting('colorTheme', ColorTheme.fallback.name);
              }
              await ref.putSetting('themeMode', m.name);
            },
          ),
      ],
    );
  }
}

/// The bottom bar as it will look with the tabs picked so far.
class TabBarPreview extends ConsumerWidget {
  const TabBarPreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinned = pinnedDests(settingsOf(ref).raw['tabBar']);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Container(
          key: const Key('tab-bar-preview'),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(color: AppColors.divider),
          ),
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: TabBarRow(
            dests: [...pinned, moreDest],
            selected: pinned.first,
            onTap: (_) {},
            onLongPress: () {},
          ),
        ),
      ),
    );
  }
}
