import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/db/database.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import 'more_screen.dart';

/// Ayat and hadith saved from the Today cards, with their references.
class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(bookmarksProvider).value ?? const <Bookmark>[];
    final hadith = ref.watch(hadithByIdProvider).value ?? const {};
    return ScreenBody(
      gap: 10,
      children: [
        const MoreTitle('Saved'),
        if (saved.isEmpty)
          const EmptyState(
            icon: Icons.bookmark_border,
            title: 'Nothing saved yet',
            body: 'Choose Save in the menu of an ayah or hadith card on Today to keep it here.',
          ),
        for (final b in saved)
          NCard(
            key: Key('saved-${b.kind}-${b.ref}'),
            gap: 8,
            children: [
              Row(
                children: [
                  Expanded(child: Kicker(b.kind == 'ayah' ? 'Ayah' : 'Hadith')),
                  IconButton(
                    tooltip: tr('Remove from Saved'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.bookmark, color: AppColors.sage600),
                    onPressed: () => ref
                        .read(databaseProvider)
                        .toggleBookmark(
                          b.kind,
                          b.ref,
                          ref.read(clockProvider).now(),
                        ),
                  ),
                ],
              ),
              ...switch ((b.kind, hadith[b.ref])) {
                // Hadith text is bundled, so it shows verbatim offline.
                ('hadith', final h?) => [
                  if (h.arabic != null)
                    ArabicBlock(h.arabic!, size: 22, maxLines: 3),
                  Text(
                    h.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, height: 1.5),
                  ),
                  Text('${h.source} · ${h.translator}', style: meta()),
                ],
                ('ayah', _) => [
                  Tr("Qur'an {0}", args: [b.ref], style: titleStyle()),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: Key('saved-open-${b.ref}'),
                      onPressed: () {
                        final p = b.ref.split(':');
                        context.go('/more/mushaf/${p.first}?ayah=${p.last}');
                      },
                      child: const Tr('Open in Read the Quran'),
                    ),
                  ),
                ],
                _ => [Text(b.ref, style: meta())],
              },
            ],
          ),
      ],
    );
  }
}
