import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/nav_tabs.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

/// Settings → Tab bar: pick which places sit in the bottom bar and in what
/// order. Today is always there and More always closes the bar; the bar
/// scrolls sideways when the tabs don't fit.
class TabsSection extends ConsumerWidget {
  const TabsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = settingsOf(ref).raw['tabBar'];
    final pinned = pinnedDests(raw);
    final others = navDests.where((d) => !pinned.contains(d)).toList();
    final full = pinned.length >= maxPinned;
    Future<void> save(List<NavDest> list) =>
        ref.putSetting('tabBar', encodeTabs(list));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NCard(
          gap: 6,
          children: [
            Text(tr('In your tab bar'), style: titleStyle()),
            Text(
              tr(
                'Drag to change the order. More always comes last, and the bar scrolls when the tabs do not fit.',
              ),
              style: meta(size: 13),
            ),
            ReorderableListView(
              key: const Key('tabs-pinned'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) {
                final list = [...pinned];
                list.insert(to, list.removeAt(from));
                save(list);
              },
              children: [
                for (final (i, d) in pinned.indexed)
                  _DestRow(
                    key: ValueKey('pinned-${d.id}'),
                    dest: d,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (d.id != 'today')
                          IconButton(
                            key: Key('unpin-${d.id}'),
                            tooltip: tr('Remove {0} from the tab bar', [
                              tr(d.title),
                            ]),
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => save([...pinned]..remove(d)),
                          )
                        else
                          Tooltip(
                            message: tr('Today always stays in the bar'),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Icon(
                                Icons.lock_outline,
                                size: 20,
                                color: AppColors.neutral600,
                              ),
                            ),
                          ),
                        ReorderableDragStartListener(
                          index: i,
                          child: Semantics(
                            label: tr('Drag to reorder'),
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Move buttons for TalkBack, where dragging is hard.
                    onMoveUp: i == 0
                        ? null
                        : () => save(
                            [...pinned]
                              ..insert(i - 1, pinned[i])
                              ..removeAt(i + 1),
                          ),
                    onMoveDown: i == pinned.length - 1
                        ? null
                        : () => save(
                            [...pinned]
                              ..insert(i + 2, pinned[i])
                              ..removeAt(i),
                          ),
                  ),
              ],
            ),
            _DestRow(
              key: const ValueKey('pinned-more'),
              dest: moreDest,
              trailing: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  Icons.lock_outline,
                  size: 20,
                  color: AppColors.neutral600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        NCard(
          gap: 6,
          children: [
            Text(tr('Add to the tab bar'), style: titleStyle()),
            if (full)
              Note(
                tr('The bar holds {0} tabs. Remove one to add another.', [
                  maxPinned,
                ]),
              ),
            if (others.isEmpty) Note(tr('Everything is in your tab bar.')),
            for (final d in others)
              _DestRow(
                key: ValueKey('other-${d.id}'),
                dest: d,
                trailing: IconButton(
                  key: Key('pin-${d.id}'),
                  tooltip: tr('Add {0} to the tab bar', [tr(d.title)]),
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: full ? null : () => save([...pinned, d]),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const Key('tabs-reset'),
            onPressed: raw == null ? null : () => save(pinnedDests(null)),
            child: Text(tr('Reset to the default tabs')),
          ),
        ),
      ],
    );
  }
}

class _DestRow extends StatelessWidget {
  const _DestRow({
    super.key,
    required this.dest,
    required this.trailing,
    this.onMoveUp,
    this.onMoveDown,
  });
  final NavDest dest;
  final Widget trailing;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) => Semantics(
    customSemanticsActions: {
      CustomSemanticsAction(label: tr('Move up')): ?onMoveUp,
      CustomSemanticsAction(label: tr('Move down')): ?onMoveDown,
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          Icon(dest.icon, color: AppColors.sage600),
          const SizedBox(width: 14),
          Expanded(
            child: Text(tr(dest.title), style: const TextStyle(fontSize: 16)),
          ),
          trailing,
        ],
      ),
    ),
  );
}
