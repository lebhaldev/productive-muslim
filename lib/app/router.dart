import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/day_key.dart';
import '../features/calendar/calendar_screen.dart';
import '../features/duas/duas_screen.dart';
import '../features/fasting/fasting_screen.dart';
import '../features/habits/habits_screen.dart';
import '../features/journal/journal_screen.dart';
import '../features/listen/listen_screen.dart';
import '../features/more/activities_screen.dart';
import '../features/more/more_screen.dart';
import '../features/more/reflect_screen.dart';
import '../features/more/saved_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/prayer/prayer_screen.dart';
import '../features/qibla/qibla_screen.dart';
import '../features/quran/quran_reading_screen.dart';
import '../features/tasbih/tasbih_screen.dart';
import '../features/today/today_screen.dart';
import '../features/welcome/welcome_screen.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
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
      builder: (context, state, shell) => AppShell(shell: shell),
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
                  path: 'fasting',
                  builder: (_, _) => const FastingScreen(),
                ),
                GoRoute(
                  path: 'reflect',
                  builder: (_, _) => const ReflectScreen(),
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

class _Tab {
  const _Tab(this.id, this.icon, this.label);

  /// English name, used for test keys whatever the UI language.
  final String id;
  final IconData icon;
  final String Function(AppLocalizations) label;
}

final _tabs = [
  _Tab('Today', Icons.wb_sunny_outlined, (l) => l.tabToday),
  _Tab('Prayer', Icons.mosque_outlined, (_) => tr('Prayer')),
  _Tab('Habits', Icons.check, (l) => l.tabHabits),
  _Tab('Journal', Icons.edit_outlined, (l) => l.tabJournal),
  _Tab('More', Icons.more_horiz, (l) => l.tabMore),
];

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
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _maybeFirstRun(context, ref);
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: SafeArea(
              bottom: false,
              child: FadeOnChange(trigger: shell.currentIndex, child: shell),
            ),
          ),
          // Recitation keeps playing between tabs; this bar controls it.
          const NowPlayingBar(),
        ],
      ),
      // Nav labels scale up to 1.4x; larger sizes would push five tabs off
      // screen, and each tab still has its spoken label.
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
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: _NavButton(
                    tab: _tabs[i],
                    selected: shell.currentIndex == i,
                    onTap: () {
                      // Journal tab always opens on today, as in the design.
                      if (i == 3) {
                        ref
                            .read(selectedDayProvider.notifier)
                            .set(dayKey(ref.read(clockProvider).now()));
                      }
                      shell.goBranch(
                        i,
                        initialLocation: i == shell.currentIndex,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });
  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = tab.label(AppLocalizations.of(context));
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: Key('tab-${tab.id}'),
        onTap: onTap,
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
                child: Icon(tab.icon, size: 20, color: AppColors.text),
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
