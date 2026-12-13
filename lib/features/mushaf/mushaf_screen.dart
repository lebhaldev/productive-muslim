import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/content/mushaf.dart';
import '../../data/content/quran_client.dart';
import '../../data/content/recitation.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../../widgets/motion.dart';
import '../more/more_screen.dart';
import '../settings/settings_widgets.dart';

final mushafClientProvider = Provider<MushafClient>(
  (ref) => MushafClient(
    ref.watch(httpClientProvider),
    ref.watch(databaseProvider),
    ref.watch(clockProvider).now,
  ),
);

/// Surah [n] with the app's translation, from the phone or AlQuran Cloud.
final mushafSurahProvider = FutureProvider.family<MushafSurah, int>(
  (ref, n) async {
    // Only the translation matters here; other settings must not reload it.
    final t = await ref.watch(
      settingsProvider.selectAsync((s) => s.translation),
    );
    return ref
        .watch(mushafClientProvider)
        .surah(n, translation: alQuranCloudTranslation(t));
  },
  // The screen offers "Try again"; no silent retries over a bad connection.
  retry: (_, _) => null,
);

/// Reader settings, kept in the key/value settings table.
extension MushafSettings on AppSettings {
  /// Where reading stopped: `surah:ayah` in `mushafLast`.
  ({int surah, int ayah})? get mushafLast {
    final p = (raw['mushafLast'] ?? '').split(':');
    if (p.length != 2) return null;
    final s = int.tryParse(p[0]);
    final a = int.tryParse(p[1]);
    if (s == null || a == null || s < 1 || s > 114 || a < 1) return null;
    return (surah: s, ayah: a);
  }

  /// Arabic text size in the reader.
  double get mushafSize =>
      (double.tryParse(raw['mushafSize'] ?? '') ?? mushafDefaultSize).clamp(
        mushafMinSize,
        mushafMaxSize,
      );

  /// Translations under each ayah; off by default for Arabic-only content.
  bool get mushafTranslation => switch (raw['mushafTranslation']) {
    'true' => true,
    'false' => false,
    _ => !arabicOnly,
  };
}

const mushafDefaultSize = 28.0;
const mushafMinSize = 20.0;
const mushafMaxSize = 48.0;

/// Credit lines required by AlQuran Cloud's and Tanzil's terms.
class MushafCredits extends StatelessWidget {
  const MushafCredits({super.key, this.translator});
  final String? translator;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('mushaf-credits'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Tr(
        'Quran text: Tanzil Project (tanzil.net), Uthmani script, via AlQuran Cloud.',
        style: meta(size: 11),
      ),
      if (translator != null)
        Tr(
          'Translation: {0}, via AlQuran Cloud.',
          args: [translator],
          style: meta(size: 11),
        ),
    ],
  );
}

/// More → Quran text: the 114 surahs; each opens in the reader.
class MushafScreen extends ConsumerWidget {
  const MushafScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surahs = ref.watch(surahsProvider);
    final last = settingsOf(ref).mushafLast;
    final names = {
      for (final s in surahs.value ?? const <SurahInfo>[]) s.number: s,
    };
    return ScreenBody(
      children: [
        const MoreTitle('Read the Quran'),
        if (last != null)
          NavRow(
            key: const Key('mushaf-continue'),
            icon: Icons.bookmark_outline,
            title: 'Continue reading',
            sub: tr('{0} · ayah {1}', [
              names[last.surah]?.englishName ?? tr('Surah {0}', [last.surah]),
              last.ayah,
            ]),
            onTap: () =>
                context.go('/more/mushaf/${last.surah}?ayah=${last.ayah}'),
          ),
        surahs.when(
          loading: () => const NCard(children: [LinearProgressIndicator()]),
          error: (e, _) => NCard(
            children: [
              Note(
                e is ContentSourceException
                    ? tr('{0} could not be reached', [e.source])
                    : tr('The list of surahs could not load.'),
                warn: true,
              ),
              const Note(
                'The list of surahs needs a connection once; then it stays on this phone.',
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => ref.invalidate(surahsProvider),
                  child: const Tr('Try again'),
                ),
              ),
            ],
          ),
          data: (list) => Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, s) in list.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 58,
                      color: AppColors.divider,
                    ),
                  _SurahRow(s),
                ],
              ],
            ),
          ),
        ),
        const Note(
          'Each surah is fetched once from AlQuran Cloud and then kept on this phone, so it opens without a connection.',
        ),
        const MushafCredits(),
      ],
    );
  }
}

class _SurahRow extends StatelessWidget {
  const _SurahRow(this.s);
  final SurahInfo s;

  @override
  Widget build(BuildContext context) => InkWell(
    key: Key('mushaf-surah-${s.number}'),
    onTap: () => context.go('/more/mushaf/${s.number}'),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          _NumberMark(s.number, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.englishName, style: titleStyle(size: 16)),
                const SizedBox(height: 2),
                Tr('{0} ayat', args: [s.ayahs], style: meta(size: 13)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: AppColors.neutral600),
        ],
      ),
    ),
  );
}

/// A number in a ring: surah numbers in the list, ayah markers in the reader.
class _NumberMark extends StatelessWidget {
  const _NumberMark(this.n, {this.size = 34, this.filled = false});
  final int n;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minWidth: size, minHeight: size),
    padding: const EdgeInsets.symmetric(horizontal: 4),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: filled ? AppColors.sage600 : null,
      shape: BoxShape.circle,
      border: Border.all(color: AppColors.sage600, width: 1.5),
    ),
    child: Text(
      '$n',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: filled ? AppColors.bg : AppColors.sage900,
      ),
    ),
  );
}

/// More → Quran text → a surah: the Arabic exactly as received, in the
/// chosen Arabic font, with the translation under each ayah. Plays the
/// chosen reciter from any ayah and follows the recitation.
class MushafReaderScreen extends ConsumerStatefulWidget {
  const MushafReaderScreen({super.key, required this.surah, this.ayah});
  final int surah;

  /// Ayah to open at; otherwise the last read one in this surah.
  final int? ayah;

  @override
  ConsumerState<MushafReaderScreen> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<MushafReaderScreen> {
  final _scroll = ScrollController();
  final _list = GlobalKey();
  final _keys = <int, GlobalKey>{};
  int? _selected;
  bool _opened = false;

  /// Ayah number of each queued recording, when this screen started it.
  List<int>? _audioNumbers;

  String get _queue => 'surah:${widget.surah}';

  @override
  void initState() {
    super.initState();
    _selected = widget.ayah;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int? _playingAyah(PlaybackState p) {
    if (p.queueId != _queue) return null;
    final nums = _audioNumbers;
    if (nums != null && p.index < nums.length) return nums[p.index];
    return p.index + 1;
  }

  void _saveLast(int ayah) {
    final value = '${widget.surah}:$ayah';
    if (ref.read(settingsProvider).value?.raw['mushafLast'] != value) {
      ref.putSetting('mushafLast', value);
    }
  }

  /// Scrolls [ayah] into view. Rows are built lazily, so jump near it
  /// first by its share of the surah, then line it up exactly.
  Future<void> _reveal(int ayah, int count, {bool animate = true}) async {
    final duration = animate
        ? motion(context, const Duration(milliseconds: 300))
        : Duration.zero;
    for (var tries = 0; tries < 6; tries++) {
      if (!mounted) return;
      final ctx = _keys[ayah]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: 0.1, duration: duration);
        return;
      }
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      p.jumpTo(
        (p.maxScrollExtent * (ayah - 1) / count).clamp(0, p.maxScrollExtent),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  /// Remembers the first ayah in view once scrolling stops.
  /// While this surah is recited, the ayah being read is the place instead.
  bool _onScrollEnd(ScrollEndNotification n) {
    final p = ref.read(playbackProvider).value;
    if (p != null && _playingAyah(p) != null) return false;
    final listBox = _list.currentContext?.findRenderObject();
    if (listBox is! RenderBox) return false;
    int? first;
    for (final MapEntry(key: ayah, value: k) in _keys.entries) {
      final box = k.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: listBox).dy;
      if (top + box.size.height > 24 && (first == null || ayah < first)) {
        first = ayah;
      }
    }
    if (first != null) _saveLast(first);
    return false;
  }

  Future<void> _playFrom(int ayah) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final reciter = settingsOf(ref).reciter;
    setState(() => _selected = ayah);
    _saveLast(ayah);
    try {
      final list = await ref
          .read(recitationClientProvider)
          .surahAudio(widget.surah, reciter);
      if (list.isEmpty) return;
      final start = list.indexWhere((a) => a.numberInSurah >= ayah);
      _audioNumbers = [for (final a in list) a.numberInSurah];
      await ref.read(recitationPlayerProvider).play(_queue, [
        for (final a in list) a.url,
      ], start: start < 0 ? 0 : start);
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            e is ContentSourceException
                ? tr('{0} could not be reached', [e.source])
                : tr('The recitation could not be played.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final surah = ref.watch(mushafSurahProvider(widget.surah));
    final settings = settingsOf(ref);
    final size = settings.mushafSize;
    final showTranslation = settings.mushafTranslation;
    final playback = ref.watch(playbackProvider).value ?? idlePlayback;
    final playing = _playingAyah(playback);
    final saved = {
      for (final b in ref.watch(bookmarksProvider).value ?? const [])
        if (b.kind == 'ayah') b.ref,
    };
    final count = surah.value?.ayahs.length ?? 0;

    // Follow the recitation: keep the ayah being read in view.
    ref.listen(playbackProvider, (prev, next) {
      final before = prev?.value == null ? null : _playingAyah(prev!.value!);
      final now = next.value == null ? null : _playingAyah(next.value!);
      if (now != null && now != before && count > 0) {
        _saveLast(now);
        _reveal(now, count);
      }
    });

    final title = MoreTitle(
      surah.value?.englishName ?? tr('Surah {0}', [widget.surah]),
      backTo: '/more/mushaf',
      backTooltip: 'Back to the list of surahs',
    );

    return surah.when(
      loading: () => ScreenBody(
        children: [
          title,
          const NCard(children: [LinearProgressIndicator()]),
        ],
      ),
      error: (e, _) => ScreenBody(
        children: [
          title,
          NCard(
            children: [
              Note(
                e is ContentSourceException
                    ? tr('{0} could not be reached', [e.source])
                    : tr('This surah could not load.'),
                warn: true,
              ),
              const Note(
                'A surah needs a connection the first time it opens; after that it reads offline.',
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const Key('mushaf-retry'),
                  onPressed: () =>
                      ref.invalidate(mushafSurahProvider(widget.surah)),
                  child: const Tr('Try again'),
                ),
              ),
            ],
          ),
        ],
      ),
      data: (s) {
        if (!_opened) {
          _opened = true;
          final last = settings.mushafLast;
          final start =
              widget.ayah ??
              (last?.surah == widget.surah ? last!.ayah : null) ??
              1;
          _selected ??= start;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _saveLast(start.clamp(1, s.ayahs.length));
            if (start > 1) _reveal(start, s.ayahs.length, animate: false);
          });
        }
        final from = (_selected ?? 1).clamp(1, s.ayahs.length);
        final header = [
          title,
          _controls(s, playback, playing, from, size, showTranslation),
        ];
        final footer = [
          const SizedBox(height: 8),
          MushafCredits(translator: s.translator),
        ];
        return NotificationListener<ScrollEndNotification>(
          onNotification: _onScrollEnd,
          child: ListView.builder(
            key: _list,
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: header.length + s.ayahs.length + footer.length,
            itemBuilder: (context, i) {
              if (i < header.length) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: header[i],
                );
              }
              final j = i - header.length;
              if (j >= s.ayahs.length) return footer[j - s.ayahs.length];
              final a = s.ayahs[j];
              final ayahRef = '${s.number}:${a.number}';
              return _AyahTile(
                key: _keys.putIfAbsent(a.number, GlobalKey.new),
                ayah: a,
                size: size,
                showTranslation: showTranslation,
                playing: playing == a.number,
                selected: playing == null && _selected == a.number,
                saved: saved.contains(ayahRef),
                onTap: () {
                  setState(() => _selected = a.number);
                  _saveLast(a.number);
                },
                onPlay: () => _playFrom(a.number),
                onSave: () => ref
                    .read(databaseProvider)
                    .toggleBookmark(
                      'ayah',
                      ayahRef,
                      ref.read(clockProvider).now(),
                    ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _controls(
    MushafSurah s,
    PlaybackState p,
    int? playing,
    int from,
    double size,
    bool showTranslation,
  ) {
    final mine = p.queueId == _queue;
    final player = ref.read(recitationPlayerProvider);
    return NCard(
      gap: 10,
      children: [
        Row(
          children: [
            IconButton.filled(
              key: const Key('mushaf-play'),
              iconSize: 30,
              tooltip: mine && p.playing ? tr('Pause') : tr('Play'),
              onPressed: () {
                if (mine && p.playing) {
                  player.pause();
                } else if (mine) {
                  player.resume();
                } else {
                  _playFrom(from);
                }
              },
              icon: Icon(mine && p.playing ? Icons.pause : Icons.play_arrow),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Tr(
                mine && playing != null ? 'Ayah {0} of {1}' : 'From ayah {0}',
                key: const Key('mushaf-position'),
                args: mine && playing != null
                    ? [playing, s.ayahs.length]
                    : [from],
                style: titleStyle(size: 15),
              ),
            ),
            RoundIconButton(
              icon: Icons.text_decrease,
              label: 'Smaller text',
              onPressed: size <= mushafMinSize
                  ? null
                  : () => ref.putSetting('mushafSize', '${size - 4}'),
            ),
            const SizedBox(width: 8),
            RoundIconButton(
              icon: Icons.text_increase,
              label: 'Larger text',
              onPressed: size >= mushafMaxSize
                  ? null
                  : () => ref.putSetting('mushafSize', '${size + 4}'),
            ),
          ],
        ),
        if (mine && p.loading) const LinearProgressIndicator(),
        if (s.translationEdition != null)
          Row(
            children: [
              Expanded(child: Tr('Show translation', style: meta(size: 14))),
              Switch(
                key: const Key('mushaf-translation'),
                value: showTranslation,
                onChanged: (v) => ref.putSetting('mushafTranslation', '$v'),
              ),
            ],
          ),
      ],
    );
  }
}

class _AyahTile extends StatelessWidget {
  const _AyahTile({
    super.key,
    required this.ayah,
    required this.size,
    required this.showTranslation,
    required this.playing,
    required this.selected,
    required this.saved,
    required this.onTap,
    required this.onPlay,
    required this.onSave,
  });
  final MushafAyah ayah;
  final double size;
  final bool showTranslation;
  final bool playing;
  final bool selected;
  final bool saved;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: playing,
        child: AnimatedContainer(
          duration: motion(context, const Duration(milliseconds: 200)),
          decoration: BoxDecoration(
            color: playing ? AppColors.sage200 : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(
              color: selected ? AppColors.sage400 : Colors.transparent,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadii.lg),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Semantics(
                          label: tr('Ayah {0}', [ayah.number]),
                          excludeSemantics: true,
                          child: _NumberMark(ayah.number, filled: playing),
                        ),
                        const Spacer(),
                        IconButton(
                          key: Key('mushaf-play-${ayah.number}'),
                          tooltip: tr('Play from this ayah'),
                          icon: Icon(
                            Icons.play_circle_outline,
                            color: AppColors.neutral700,
                          ),
                          onPressed: onPlay,
                        ),
                        IconButton(
                          key: Key('mushaf-save-${ayah.number}'),
                          tooltip: saved ? tr('Remove from Saved') : tr('Save'),
                          icon: Icon(
                            saved ? Icons.bookmark : Icons.bookmark_border,
                            color: saved
                                ? AppColors.sage600
                                : AppColors.neutral700,
                          ),
                          onPressed: onSave,
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      // Shown exactly as received, right to left.
                      child: Text(
                        ayah.arabic,
                        key: Key('mushaf-arabic-${ayah.number}'),
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.start,
                        style: arabicStyle.copyWith(
                          fontSize: size,
                          height: 2.0,
                        ),
                      ),
                    ),
                    if (showTranslation && ayah.translation != null) ...[
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Text(
                          ayah.translation!,
                          key: Key('mushaf-translation-${ayah.number}'),
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.start,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: AppColors.neutral800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
