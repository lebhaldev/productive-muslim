import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/day_key.dart';
import '../features/adhkar/adhkar_screen.dart';
import '../features/calendar/calendar_screen.dart';
import '../features/checkin/checkin_screen.dart';
import '../features/duas/duas_screen.dart';
import '../features/fasting/fasting_screen.dart';
import '../features/habits/habits_screen.dart';
import '../features/journal/journal_screen.dart';
import '../features/listen/listen_screen.dart';
import '../features/more/activities_screen.dart';
import '../features/more/more_screen.dart';
import '../features/more/reflect_screen.dart';
import '../features/more/saved_screen.dart';
import '../features/mushaf/mushaf_screen.dart';
import '../features/places/mosques_screen.dart';
import '../features/places/zakat_screen.dart';
import '../features/sadaqah/sadaqah_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/prayer/prayer_screen.dart';
import '../features/qibla/qibla_screen.dart';
import '../features/quran/quran_reading_screen.dart';
import '../features/tasbih/tasbih_screen.dart';
import '../features/today/today_screen.dart';
import '../features/welcome/welcome_screen.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import 'nav_tabs.dart';
import 'providers.dart';
import 'theme.dart';
import '../widgets/motion.dart';

GoRouter buildRouter() => GoRouter(
  initialLocation: '/today',
  routes: [
    // Settings sit outside the tabs, as their own full-screen menu.
    GoRoute(
      path: '/settings',
      builder: (_, _) => const SettingsPage(),
      routes: [
        GoRoute(
          path: ':section',
          builder: (_, state) =>
              SettingsPage(section: state.pathParameters['section']),
        ),
      ],
    ),
    GoRoute(path: '/calendar', redirect: (_, _) => '/more/calendar'),
    GoRoute(
      path: '/welcome',
      builder: (_, state) => WelcomeScreen(
        themeOnly: state.uri.queryParameters['only'] == 'theme',
      ),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) =>
          AppShell(shell: shell, path: state.uri.path),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/today', builder: (_, _) => const TodayScreen()),
          ],
        ),
        // Prayer is the heart of the day, so it has its own tab.
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/prayer',
              builder: (_, _) => const PrayerScreen(),
              routes: [
                GoRoute(path: 'qibla', builder: (_, _) => const QiblaScreen()),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/habits', builder: (_, _) => const HabitsScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/journal', builder: (_, _) => const JournalScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/more',
              builder: (_, _) => const MoreScreen(),
              routes: [
                GoRoute(
                  path: 'calendar',
                  builder: (_, _) => const CalendarScreen(),
                ),
                // Older links: Prayer and Qibla moved to the Prayer tab.
                GoRoute(path: 'prayer', redirect: (_, _) => '/prayer'),
                GoRoute(
                  path: 'activities',
                  builder: (_, _) => const ActivitiesScreen(),
                ),
                GoRoute(path: 'duas', builder: (_, _) => const DuasScreen()),
                GoRoute(path: 'saved', builder: (_, _) => const SavedScreen()),
                GoRoute(path: 'qibla', redirect: (_, _) => '/prayer/qibla'),
                GoRoute(
                  path: 'listen',
                  builder: (_, _) => const ListenScreen(),
                ),
                GoRoute(
                  path: 'tasbih',
                  builder: (_, _) => const TasbihScreen(),
                ),
                GoRoute(
                  path: 'quran',
                  builder: (_, _) => const QuranReadingScreen(),
                ),
                GoRoute(
                  path: 'mushaf',
                  builder: (_, _) => const MushafScreen(),
                  routes: [
                    GoRoute(
                      path: ':surah',
                      builder: (_, state) => MushafReaderScreen(
                        surah:
                            (int.tryParse(
                                      state.pathParameters['surah'] ?? '',
                                    ) ??
                                    1)
                                .clamp(1, 114),
                        ayah: int.tryParse(
                          state.uri.queryParameters['ayah'] ?? '',
                        ),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'fasting',
                  builder: (_, _) => const FastingScreen(),
                ),
                GoRoute(
                  path: 'reflect',
                  builder: (_, _) => const ReflectScreen(),
                ),
                GoRoute(
                  path: 'mosques',
                  builder: (_, _) => const MosquesScreen(),
                ),
                GoRoute(path: 'zakat', builder: (_, _) => const ZakatScreen()),
                GoRoute(
                  path: 'sadaqah',
                  builder: (_, _) => const SadaqahScreen(),
                ),
                GoRoute(
                  path: 'adhkar',
                  builder: (_, _) => const AdhkarScreen(),
                ),
                GoRoute(
                  path: 'checkin',
                  builder: (_, _) => const CheckinScreen(),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);

/// Opens the Journal on [day] (Today shortcut, Calendar "Open journal").
void openJournal(BuildContext context, WidgetRef ref, String day) {
  ref.read(selectedDayProvider.notifier).set(day);
  context.go('/journal');
}

/// A fresh install (no flag, no habits, no place) opens the first-run steps.
void _maybeFirstRun(BuildContext context, WidgetRef ref) {
  if (!ref.watch(firstRunEnabledProvider)) return;
  final s = ref.watch(settingsProvider).value;
  final habits = ref.watch(habitsProvider).value;
  if (s == null || habits == null) return;
  final String where;
  if (!s.onboarded &&
      habits.isEmpty &&
      s.city.isEmpty &&
      s.lat == null &&
      !s.themePicked) {
    where = '/welcome';
  } else if (!s.themePicked) {
    // Set up before themes were offered on first run: ask once.
    where = '/welcome?only=theme';
  } else {
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) context.go(where);
  });
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell, this.path = '/today'});
  final StatefulNavigationShell shell;
  final String path;

  /// Last place in each tab that is not a pinned screen, so tapping Prayer
  /// or More goes back there and not to a screen that has its own tab.
  /// Kept per router, so a new app (or test) starts fresh.
  static final _lastPlainByRouter = Expando<Map<int, String>>();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _maybeFirstRun(context, ref);
    final lastPlain = _lastPlainByRouter[shell.route] ??= {};
    final pinned = pinnedDests(settingsOf(ref).raw['tabBar']);
    final here = selectedDest(pinned, path);
    if (here == null || here.branch != null) {
      lastPlain[shell.currentIndex] = path;
    }
    final selected = here ?? moreDest;
    void open(NavDest d) {
      final branch = d.branch;
      if (branch == null) {
        if (path != d.route) context.go(d.route);
        return;
      }
      // Journal always opens on today, as in the design.
      if (d.id == 'journal') {
        ref
            .read(selectedDayProvider.notifier)
            .set(dayKey(ref.read(clockProvider).now()));
      }
      final last = lastPlain[branch];
      if (branch == shell.currentIndex) {
        shell.goBranch(branch, initialLocation: true);
      } else if (last == null) {
        shell.goBranch(branch);
      } else {
        context.go(last);
      }
    }

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: SafeArea(
              bottom: false,
              child: FadeOnChange(trigger: selected.id, child: shell),
            ),
          ),
          // Recitation keeps playing between tabs; this bar controls it.
          const NowPlayingBar(),
        ],
      ),
      // Nav labels scale up to 1.4x; each tab still has its spoken label.
      bottomNavigationBar: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Container(
          color: AppColors.surface,
          padding: EdgeInsets.fromLTRB(
            6,
            8,
            6,
            8 + MediaQuery.paddingOf(context).bottom,
          ),
          child: TabBarRow(
            dests: [...pinned, moreDest],
            selected: selected,
            onTap: open,
            onLongPress: () => context.go('/settings/tabs'),
          ),
        ),
      ),
    );
  }
}

/// The bottom bar: equal-width tabs when they fit, otherwise a row that
/// scrolls sideways (mirrored in Arabic and Urdu), keeping the selected tab
/// in view. Long-press any tab to edit the bar.
class TabBarRow extends StatefulWidget {
  const TabBarRow({
    super.key,
    required this.dests,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final List<NavDest> dests;
  final NavDest selected;
  final void Function(NavDest) onTap;
  final VoidCallback onLongPress;

  /// Narrower than this and labels would be cut.
  static const minTabWidth = 58.0;

  @override
  State<TabBarRow> createState() => _TabBarRowState();
}

class _TabBarRowState extends State<TabBarRow> {
  final _keys = <String, GlobalKey>{};

  GlobalKey _keyFor(NavDest d) => _keys.putIfAbsent(d.id, GlobalKey.new);

  @override
  void didUpdateWidget(TabBarRow old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[widget.selected.id]?.currentContext;
      if (ctx != null && Scrollable.maybeOf(ctx) != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  Widget _button(NavDest d) => _NavButton(
    key: _keyFor(d),
    dest: d,
    selected: d == widget.selected,
    onTap: () => widget.onTap(d),
    onLongPress: widget.onLongPress,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final n = widget.dests.length;
        if (n * TabBarRow.minTabWidth <= c.maxWidth) {
          return Row(
            children: [
              for (final d in widget.dests) Expanded(child: _button(d)),
            ],
          );
        }
        // Show a part of the next tab so it is clear the bar scrolls.
        final fit = (c.maxWidth / TabBarRow.minTabWidth).floor();
        final width = c.maxWidth / (fit - 0.5);
        return SingleChildScrollView(
          key: const Key('tab-bar-scroll'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final d in widget.dests)
                SizedBox(width: width, child: _button(d)),
            ],
          ),
        );
      },
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    super.key,
    required this.dest,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final NavDest dest;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final label = switch (dest.id) {
      'today' => l.tabToday,
      'habits' => l.tabHabits,
      'journal' => l.tabJournal,
      'more' => l.tabMore,
      _ => tr(dest.label),
    };
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: Key('tab-${dest.key}'),
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: selected ? AppColors.sage300 : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Icon(dest.icon, size: 20, color: AppColors.text),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
