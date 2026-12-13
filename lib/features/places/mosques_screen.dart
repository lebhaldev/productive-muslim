import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/places/mosques.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../more/more_screen.dart';
import '../settings/location_section.dart' show locationTimeLimit;

final mosqueClientProvider = Provider<MosqueClient>(
  (ref) => MosqueClient(ref.watch(httpClientProvider)),
);

/// Why the position of the phone could not be had.
enum LocateFailure { off, denied, timeout, unavailable }

typedef Located = ({double lat, double lon, LocateFailure? failure});

/// Asks for the position of the phone. Only called when the user taps
/// "Find mosques near me"; faked in tests.
final deviceLocatorProvider = Provider<Future<Located> Function()>(
  (ref) => geolocate,
);

Future<Located> geolocate() async {
  Located fail(LocateFailure f) => (lat: 0, lon: 0, failure: f);
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return fail(LocateFailure.off);
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      return fail(LocateFailure.denied);
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
        timeLimit: locationTimeLimit,
      ),
    );
    return (lat: pos.latitude, lon: pos.longitude, failure: null);
  } on TimeoutException {
    return fail(LocateFailure.timeout);
  } catch (_) {
    return fail(LocateFailure.unavailable);
  }
}

/// Opens a link in another app; false when nothing could. Faked in tests.
final linkLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  },
);

enum MosqueStep { idle, locating, searching, done }

/// The last search, kept for this session only (never saved).
class MosqueSearch {
  const MosqueSearch({
    this.step = MosqueStep.idle,
    this.mosques = const [],
    this.radiusM = MosqueClient.nearRadiusM,
    this.place,
    this.problem,
  });
  final MosqueStep step;
  final List<Mosque> mosques;
  final int radiusM;

  /// Name of the saved city, or null when the phone location was used.
  final String? place;

  /// English text of what went wrong, shown as a note.
  final String? problem;

  bool get busy => step == MosqueStep.locating || step == MosqueStep.searching;
}

class MosqueSearchNotifier extends Notifier<MosqueSearch> {
  @override
  MosqueSearch build() => const MosqueSearch();

  Future<void> nearMe() async {
    if (state.busy) return;
    state = MosqueSearch(step: MosqueStep.locating, mosques: state.mosques);
    final at = await ref.read(deviceLocatorProvider)();
    if (!ref.mounted) return;
    final failure = at.failure;
    if (failure != null) {
      state = MosqueSearch(
        problem: switch (failure) {
          LocateFailure.off =>
            'Location is turned off on this phone. Turn it on, or use your '
                'saved city instead.',
          LocateFailure.denied =>
            'Location permission was not granted. You can use your saved '
                'city instead.',
          LocateFailure.timeout =>
            'Your location took too long to find. Try again outdoors, or use '
                'your saved city instead.',
          LocateFailure.unavailable =>
            'Location is unavailable. You can use your saved city instead.',
        },
      );
      return;
    }
    await _search(at.lat, at.lon, null);
  }

  Future<void> nearCity(double lat, double lon, String place) async {
    if (state.busy) return;
    await _search(lat, lon, place);
  }

  Future<void> _search(double lat, double lon, String? place) async {
    state = MosqueSearch(step: MosqueStep.searching, place: place);
    try {
      final r = await ref.read(mosqueClientProvider).nearby(lat, lon);
      if (!ref.mounted) return;
      state = MosqueSearch(
        step: MosqueStep.done,
        mosques: r.mosques,
        radiusM: r.radiusM,
        place: place,
      );
    } on MosqueSearchException catch (e) {
      if (!ref.mounted) return;
      state = MosqueSearch(
        problem: switch (e.kind) {
          MosqueError.offline =>
            'You seem to be offline. Connect to the internet and try again.',
          MosqueError.busy =>
            'The map service is busy right now. Try again in a minute.',
          MosqueError.failed =>
            'Mosques could not be loaded just now. Try again later.',
        },
      );
    }
  }
}

final mosqueSearchProvider =
    NotifierProvider<MosqueSearchNotifier, MosqueSearch>(
      MosqueSearchNotifier.new,
    );

/// 450 m, 1.2 km, 12 km, formatted for the interface language.
String formatDistance(double metres) {
  if (metres < 1000) {
    final m = math.max(10, (metres / 10).round() * 10);
    return tr('{0} m', [NumberFormat.decimalPattern().format(m)]);
  }
  final km = metres / 1000;
  return tr('{0} km', [NumberFormat(km < 10 ? '0.0' : '0').format(km)]);
}

/// True when [s] has Arabic-script letters, which need a face that has them.
bool hasArabicScript(String s) => s.runes.any(
  (c) =>
      (c >= 0x0600 && c <= 0x06FF) ||
      (c >= 0x0750 && c <= 0x077F) ||
      (c >= 0xFB50 && c <= 0xFDFF) ||
      (c >= 0xFE70 && c <= 0xFEFF),
);

const osmCopyright = 'https://www.openstreetmap.org/copyright';

/// More → Mosques nearby: OpenStreetMap places of worship tagged Muslim,
/// searched only when the user taps.
class MosquesScreen extends ConsumerWidget {
  const MosquesScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, Mosque m) async {
    final launch = ref.read(linkLauncherProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final label = m.name ?? tr('Mosque');
    if (await launch(m.geoUri(label))) return;
    if (await launch(m.webUri)) return;
    messenger?.showSnackBar(
      SnackBar(content: Tr('No app on this phone could open the map.')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = settingsOf(ref);
    final search = ref.watch(mosqueSearchProvider);
    final notifier = ref.read(mosqueSearchProvider.notifier);
    final lat = s.lat, lon = s.lon;
    final city = s.placeName ?? (s.city.isEmpty ? null : s.city);
    final hasCity = lat != null && lon != null;

    return ScreenBody(
      children: [
        const MoreTitle('Mosques nearby'),
        NCard(
          gap: 10,
          children: [
            const Tr('Find mosques listed on OpenStreetMap near you.'),
            FilledButton.icon(
              key: const Key('mosques-near-me'),
              onPressed: search.busy ? null : notifier.nearMe,
              icon: const Icon(Icons.my_location, size: 18),
              label: const Tr('Find mosques near me'),
            ),
            if (hasCity)
              OutlinedButton.icon(
                key: const Key('mosques-saved-city'),
                onPressed: search.busy
                    ? null
                    : () =>
                          notifier.nearCity(lat, lon, city ?? tr('your city')),
                icon: const Icon(Icons.location_city_outlined, size: 18),
                label: const Tr('Use my saved city instead'),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const Key('mosques-set-city'),
                  onPressed: () => context.go('/settings/location'),
                  child: const Tr('Set a city to search without location'),
                ),
              ),
            const Note(
              'Your location is asked for only when you tap. It is rounded '
              'to about 100 m, sent to the OpenStreetMap Overpass service for '
              'this search, and not stored.',
            ),
          ],
        ),
        if (search.busy)
          Row(
            key: const Key('mosques-loading'),
            children: [
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Tr(
                  search.step == MosqueStep.locating
                      ? 'Finding your location…'
                      : 'Looking for mosques…',
                ),
              ),
            ],
          ),
        if (search.problem != null)
          NCard(
            key: const Key('mosques-problem'),
            children: [Note(search.problem!, warn: true)],
          ),
        if (search.step == MosqueStep.done && search.mosques.isEmpty)
          NCard(
            key: const Key('mosques-empty'),
            children: [
              EmptyState(
                icon: Icons.mosque_outlined,
                title: 'No mosques found',
                body: tr(
                  'OpenStreetMap lists no mosques within {0} km. Volunteers '
                  'add places, so some may be missing.',
                  [search.radiusM ~/ 1000],
                ),
              ),
            ],
          ),
        if (search.mosques.isNotEmpty) ...[
          Semantics(
            header: true,
            child: Text(
              search.place == null
                  ? tr('{0} within {1} km of your location', [
                      search.mosques.length,
                      search.radiusM ~/ 1000,
                    ])
                  : tr('{0} within {1} km of {2}', [
                      search.mosques.length,
                      search.radiusM ~/ 1000,
                      search.place,
                    ]),
              style: titleStyle(),
            ),
          ),
          Material(
            key: const Key('mosques-list'),
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, m) in search.mosques.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 56,
                      color: AppColors.divider,
                    ),
                  _MosqueRow(mosque: m, onTap: () => _open(context, ref, m)),
                ],
              ],
            ),
          ),
          const Note(
            'Volunteers keep these listings, so some may be missing or out '
            'of date. Tap a mosque to open it in your maps app.',
          ),
        ],
        _Attribution(
          onTap: () => ref.read(linkLauncherProvider)(Uri.parse(osmCopyright)),
        ),
      ],
    );
  }
}

class _MosqueRow extends StatelessWidget {
  const _MosqueRow({required this.mosque, required this.onTap});
  final Mosque mosque;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = mosque.name ?? tr('Mosque');
    final distance = formatDistance(mosque.distanceM);
    return Semantics(
      button: true,
      label: tr('Open {0} in maps, {1} away', [name, distance]),
      excludeSemantics: true,
      child: InkWell(
        key: Key('mosque-${mosque.osmType}-${mosque.osmId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
          child: Row(
            children: [
              Icon(Icons.mosque_outlined, color: AppColors.sage600),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: titleStyle(size: 16).copyWith(
                        fontFamily: hasArabicScript(name)
                            ? AppFonts.arabicUi
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(distance, style: meta(size: 13)),
                  ],
                ),
              ),
              Icon(Icons.open_in_new, size: 18, color: AppColors.neutral600),
            ],
          ),
        ),
      ),
    );
  }
}

/// ODbL attribution, linking to the OpenStreetMap copyright page.
class _Attribution extends StatelessWidget {
  const _Attribution({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    key: const Key('osm-attribution'),
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppRadii.md),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tr('© OpenStreetMap contributors', style: meta(size: 13)),
          const Note(
            'Map data is available under the Open Database License (ODbL).',
          ),
        ],
      ),
    ),
  );
}
