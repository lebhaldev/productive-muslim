import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/content/content_models.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../../widgets/motion.dart';
import '../../data/content/recitation.dart';
import '../listen/listen_screen.dart';
import 'share_card.dart';

enum _Kind {
  ayah('Ayah', 'Ayah of the day'),
  hadith('Hadith', 'Hadith of the day'),
  quote('Quote', 'Quote of the day');

  const _Kind(this.label, this.kicker);
  final String label;
  final String kicker;
}

/// The day's ayah, hadith and quote, each in its own card so all three
/// are readable at a glance. Tap a card to open its explanation and
/// source; "Show another" moves to the next item of that kind for today.
class ContentCards extends ConsumerStatefulWidget {
  const ContentCards({super.key});

  @override
  ConsumerState<ContentCards> createState() => _ContentCardsState();
}

class _ContentCardsState extends ConsumerState<ContentCards> {
  final _open = <_Kind>{};

  @override
  Widget build(BuildContext context) {
    final content = ref.watch(dailyContentProvider);
    final arabicOnly = settingsOf(ref).arabicOnly;
    return content.when(
      skipLoadingOnReload: true,
      loading: () => const NCard(children: [LinearProgressIndicator()]),
      error: (e, _) => NCard(
        children: [
          Tr('Daily content could not load: {0}', args: [e]),
        ],
      ),
      data: (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, k) in _Kind.values.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            _card(k, c, arabicOnly),
          ],
        ],
      ),
    );
  }

  Widget _card(_Kind kind, DailyContent c, bool arabicOnly) {
    final open = _open.contains(kind);
    final card = NCard(
      key: Key('content-card-${kind.name}'),
      onTap: () => setState(() => open ? _open.remove(kind) : _open.add(kind)),
      animateSize: true,
      children: [
        Row(
          children: [
            Expanded(child: Kicker(kind.kicker)),
            if (kind == _Kind.ayah && c.ayah.value != null)
              _PlayAyahButton(ayahRef: c.ayah.value!.ref),
            _CardMenu(
              kind: kind,
              share: _shareContent(kind, c, arabicOnly),
              savedRef: _savedRef(kind, c),
              onNext: () {
                setState(() => _open.remove(kind));
                ref
                    .read(contentOffsetsProvider.notifier)
                    .next(watchToday(ref), kind.name);
              },
            ),
          ],
        ),
        AnimatedSwitcher(
          duration: motion(context, Motion.medium),
          child: KeyedSubtree(
            key: ValueKey(
              '${kind.name}|${switch (kind) {
                _Kind.ayah => c.ayah.value?.ref,
                _Kind.hadith => c.hadith.value?.source,
                _Kind.quote => c.quote.value?.arabic.hashCode,
              }}',
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: switch (kind) {
                _Kind.ayah => _ayah(c.ayah, arabicOnly, open),
                _Kind.hadith => _hadith(c.hadith, arabicOnly, open),
                _Kind.quote => _quote(c.quote, open),
              },
            ),
          ),
        ),
      ],
    );
    return Semantics(
      hint: open
          ? null
          : tr(kind == _Kind.ayah ? 'Tap for tafsir' : 'Tap for source'),
      child: card,
    );
  }

  /// What the share image carries: always the full reference.
  ShareContent? _shareContent(_Kind kind, DailyContent c, bool arabicOnly) =>
      switch (kind) {
        _Kind.ayah => switch (c.ayah.value) {
          final a? => (
            kicker: kind.kicker,
            arabic: a.arabic,
            text: arabicOnly ? null : a.translation,
            reference: a.source,
          ),
          null => null,
        },
        _Kind.hadith => switch (c.hadith.value) {
          final h? when h.arabic != null || !arabicOnly => (
            kicker: kind.kicker,
            arabic: h.arabic ?? '',
            text: arabicOnly ? null : h.text,
            reference: h.source,
          ),
          _ => null,
        },
        _Kind.quote => switch (c.quote.value) {
          final q? => (
            kicker: kind.kicker,
            arabic: q.arabic,
            text: null,
            reference: '${q.attribution} · ${q.work}',
          ),
          null => null,
        },
      };

  /// What Saved stores for this card: the ayah ref or the hadith id.
  /// Quotes are not saved.
  String? _savedRef(_Kind kind, DailyContent c) => switch (kind) {
    _Kind.ayah => c.ayah.value?.ref,
    _Kind.hadith => c.hadith.value?.id,
    _Kind.quote => null,
  };

  List<Widget> _ayah(ContentSlot<Ayah> slot, bool arabicOnly, bool open) {
    final a = slot.value;
    if (a == null) return [_error(slot.error!)];
    final fetched = slot.fetchedAt == null
        ? ''
        : DateFormat('d MMM HH:mm').format(slot.fetchedAt!);
    final tafsir = open ? ref.watch(tafsirProvider(a.ref)).value : null;
    return [
      ArabicBlock(a.arabic, maxLines: open ? null : 4),
      if (!arabicOnly) ..._gap(_body(a.translation, open: open)),
      ..._gap(_sourceRow(a.source, open)),
      // Offline with an earlier day's ayah: say so instead of passing it off
      // as today's (review R3).
      if (slot.stale && slot.fetchedAt != null)
        ..._gap(
          Tr(
            'Last saved ayah · {0}',
            args: [DateFormat('d MMM').format(slot.fetchedAt!)],
            style: meta(color: AppColors.accent700),
          ),
        ),
      if (open) ...[
        if (tafsir != null) ...[
          ..._gap(const Divider(height: 8)),
          ..._gap(const Kicker('Tafsir')),
          ..._gap(
            Text(
              tafsir.arabic,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: arabicStyle.copyWith(fontSize: 17, height: 1.8),
            ),
          ),
          ..._gap(Text(tafsir.arabicSource, style: meta(size: 11))),
          if (!arabicOnly) ...[
            ..._gap(_body(tafsir.english, open: open)),
            ..._gap(Text(tafsir.englishSource, style: meta(size: 11))),
          ],
        ] else
          ..._gap(Tr('No tafsir is bundled for this ayah.', style: meta())),
        ..._gap(
          Tr(
            'Edition: {0} · fetched {1} · {2}',
            args: [a.edition, fetched, a.sourceUrl],
            style: meta(size: 11),
          ),
        ),
      ],
    ];
  }

  List<Widget> _hadith(ContentSlot<Hadith> slot, bool arabicOnly, bool open) {
    final h = slot.value;
    if (h == null) return [_error(slot.error!)];
    return [
      // Arabic copied verbatim from the same dataset (CR-7).
      if (h.arabic != null)
        ArabicBlock(h.arabic!, size: 22, maxLines: open ? null : 4),
      if (!(arabicOnly && h.arabic != null))
        ..._gap(_body(h.text, open: open), first: h.arabic == null),
      ..._gap(_sourceRow(h.source, open)),
      if (open) ...[
        // No reviewed explanation exists for this dataset yet; none is
        // ever written by the app (CR-1, CR-4).
        ..._gap(
          Tr(
            'No reviewed explanation is available for this hadith yet.',
            style: meta(),
          ),
        ),
        ..._gap(
          Text(
            [h.bookName, 'English: ${h.translator}', ?h.sourceUrl].join(' · '),
            style: meta(size: 11),
          ),
        ),
      ],
    ];
  }

  List<Widget> _quote(ContentSlot<Quote> slot, bool open) {
    final q = slot.value;
    if (q == null) return [_error(slot.error!)];
    return [
      // Arabic only: there is no translation we may show (CR-7).
      ArabicBlock(q.arabic, size: 22, maxLines: open ? null : 4),
      ..._gap(_sourceRow('${q.attribution} · ${q.work}', open)),
      if (open) ...[
        ..._gap(
          const Align(
            alignment: Alignment.centerLeft,
            child: Tag('Encouragement, not scripture', sage: true),
          ),
        ),
        ..._gap(
          Text(
            ['OpenITI corpus', ?q.locator, ?q.sourceUrl].join(' · '),
            style: meta(size: 11),
          ),
        ),
      ],
    ];
  }

  List<Widget> _gap(Widget w, {bool first = false}) => [
    if (!first) const SizedBox(height: 8),
    w,
  ];

  Widget _body(String text, {required bool open}) => Text(
    text,
    maxLines: open ? null : 4,
    overflow: open ? null : TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 15, height: 1.5),
  );

  /// The reference line, with a quiet chevron that says the card opens.
  Widget _sourceRow(String source, bool open) => Row(
    children: [
      Expanded(child: Text(source, style: meta())),
      ExcludeSemantics(
        child: AnimatedRotation(
          turns: open ? 0.5 : 0,
          duration: motion(context, Motion.quick),
          child: Icon(Icons.expand_more, size: 20, color: AppColors.neutral600),
        ),
      ),
    ],
  );

  Widget _error(String error) =>
      Text(error, style: meta(size: 13, color: AppColors.neutral800));
}

enum _CardAction { share, save, next }

/// Share, Save and "Show another" behind one quiet menu, so the card
/// leads with its text rather than a row of icons.
class _CardMenu extends ConsumerWidget {
  const _CardMenu({
    required this.kind,
    required this.share,
    required this.savedRef,
    required this.onNext,
  });
  final _Kind kind;
  final ShareContent? share;

  /// Adds the card's ayah or hadith to More → Saved, or removes it.
  final String? savedRef;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved =
        savedRef != null &&
        (ref.watch(bookmarksProvider).value ?? const []).any(
          (b) => b.kind == kind.name && b.ref == savedRef,
        );
    PopupMenuItem<_CardAction> item(
      _CardAction value,
      String key,
      IconData icon,
      String label,
    ) => PopupMenuItem(
      key: Key(key),
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.neutral700),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ],
      ),
    );
    return PopupMenuButton<_CardAction>(
      key: Key('content-more-${kind.name}'),
      tooltip: tr('More options'),
      icon: Icon(Icons.more_horiz, color: AppColors.neutral700),
      color: AppColors.neutral100,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      itemBuilder: (_) => [
        if (share != null)
          item(
            _CardAction.share,
            'content-share-${kind.name}',
            Icons.ios_share,
            tr('Share as image'),
          ),
        if (savedRef != null)
          item(
            _CardAction.save,
            'save-${kind.name}',
            saved ? Icons.bookmark : Icons.bookmark_border,
            saved ? tr('Remove from Saved') : tr('Save'),
          ),
        item(
          _CardAction.next,
          'content-next-${kind.name}',
          Icons.autorenew,
          tr('Show another {0}', [kind.label.toLowerCase()]),
        ),
      ],
      onSelected: (a) {
        switch (a) {
          case _CardAction.share:
            showShareCard(context, share!);
          case _CardAction.save:
            ref
                .read(databaseProvider)
                .toggleBookmark(
                  kind.name,
                  savedRef!,
                  ref.read(clockProvider).now(),
                );
          case _CardAction.next:
            onNext();
        }
      },
    );
  }
}

/// Plays the ayah in the chosen reciter's voice, or pauses it.
class _PlayAyahButton extends ConsumerWidget {
  const _PlayAyahButton({required this.ayahRef});
  final String ayahRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(playbackProvider).value ?? idlePlayback;
    final queue = 'ayah:$ayahRef';
    final mine = p.queueId == queue;
    final player = ref.read(recitationPlayerProvider);
    return IconButton(
      key: const Key('content-play-ayah'),
      tooltip: mine && p.playing ? tr('Pause') : tr('Listen'),
      icon: Icon(
        mine && p.playing
            ? Icons.pause_circle_outline
            : Icons.play_circle_outline,
        color: AppColors.neutral700,
      ),
      onPressed: () {
        if (mine && p.playing) {
          player.pause();
        } else if (mine) {
          player.resume();
        } else {
          final reciter = settingsOf(ref).reciter;
          playRecitation(
            context,
            ref,
            queue,
            (c) async => [await c.ayahAudio(ayahRef, reciter)],
          );
        }
      },
    );
  }
}
