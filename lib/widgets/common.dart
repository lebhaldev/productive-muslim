import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../l10n/strings.dart';
import 'motion.dart';

/// Scrollable screen body with the design's 20px side padding. Children
/// that are there when the screen opens fade up in turn; ones built later
/// (scrolled into view) just appear.
class ScreenBody extends StatefulWidget {
  const ScreenBody({super.key, required this.children, this.gap = 14});
  final List<Widget> children;
  final double gap;

  @override
  State<ScreenBody> createState() => _ScreenBodyState();
}

class _ScreenBodyState extends State<ScreenBody> {
  final _opened = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final fresh =
        DateTime.now().difference(_opened) < const Duration(milliseconds: 300);
    final children = widget.children;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: widget.gap),
          Entrance(
            enabled: fresh && i < 8,
            delay: Duration(milliseconds: 45 * i),
            child: children[i],
          ),
        ],
      ],
    );
  }
}

class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Text(tr(text), style: heading(28)),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class NCard extends StatelessWidget {
  const NCard({
    super.key,
    required this.children,
    this.color,
    this.gap = 8,
    this.onTap,
    this.animateSize = false,
  });
  final List<Widget> children;
  final Color? color;
  final double gap;
  final VoidCallback? onTap;

  /// Animates height changes, e.g. when an expandable card opens.
  final bool animateSize;

  @override
  Widget build(BuildContext context) {
    Widget content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            children[i],
          ],
        ],
      ),
    );
    if (animateSize) {
      content = AnimatedSize(
        duration: motion(context, Motion.medium),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: content,
      );
    }
    return Material(
      color: color ?? AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class Kicker extends StatelessWidget {
  const Kicker(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    tr(text).toUpperCase(),
    style: TextStyle(
      fontSize: 11,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w600,
      color: AppColors.accent700,
    ),
  );
}

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.sage = false});
  final String text;
  final bool sage;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: sage ? AppColors.sage200 : AppColors.accent200,
      borderRadius: BorderRadius.circular(AppRadii.pill),
    ),
    child: Text(
      tr(text),
      style: TextStyle(
        fontSize: 12,
        color: sage ? AppColors.sage900 : AppColors.accent900,
      ),
    ),
  );
}

/// Title of a card, row or tile: the body face, semibold. The display face
/// ([heading]) is kept for screen titles, the Today greeting and section
/// headers so it stays special.
TextStyle titleStyle({double size = 17, Color? color}) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w600,
  height: 1.25,
  color: color ?? AppColors.text,
);

/// A large number (a count, pages read, days): light body face with
/// tabular figures so digits don't jump as they change.
TextStyle statStyle(double size, {Color? color}) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w300,
  height: 1.1,
  fontFeatures: const [FontFeature.tabularFigures()],
  color: color ?? AppColors.text,
);

class CardTitle extends StatelessWidget {
  const CardTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(tr(text), style: titleStyle());
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton.outlined(
    tooltip: tr(label),
    onPressed: onPressed,
    icon: Icon(icon),
    style: IconButton.styleFrom(side: BorderSide(color: AppColors.divider)),
  );
}

/// `HH:mm` for a TimeOfDay.
String hhmm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay parseHhmm(String s) {
  final p = s.split(':');
  return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
}

/// Header with a back arrow, for screens opened from a menu.
class SubScreenTitle extends StatelessWidget {
  const SubScreenTitle(
    this.text, {
    super.key,
    required this.onBack,
    required this.backTooltip,
  });
  final String text;
  final VoidCallback onBack;
  final String backTooltip;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: tr(backTooltip),
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back),
      ),
      const SizedBox(width: 4),
      Expanded(child: ScreenTitle(text)),
    ],
  );
}

/// A tappable row in a menu (More, Settings).
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.title,
    required this.sub,
    required this.onTap,
    this.icon,
    this.color,
  });
  final String title;
  final String sub;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: AppColors.sage600),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(title), style: titleStyle(size: 16)),
                    const SizedBox(height: 2),
                    Text(tr(sub), style: meta(size: 13)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppColors.neutral600),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small coloured shortcut tile (Today's Journal and Activity).
class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.color,
    required this.ink,
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
  });
  final Color color;
  final Color ink;
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 96),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: ink),
                const SizedBox(height: 6),
                Text(tr(title), style: titleStyle(color: ink)),
                const SizedBox(height: 2),
                Text(
                  tr(sub),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Arabic scripture or poetry, right to left. It sits on the card itself
/// with no tinted box, so the Arabic is the hero of the card.
class ArabicBlock extends StatelessWidget {
  const ArabicBlock(this.text, {super.key, this.size = 26, this.maxLines});
  final String text;
  final double size;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        text,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.right,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: arabicStyle.copyWith(fontSize: size, height: 2.0),
        // Generous space between lines, not above the first or below the
        // last, so the block sits close to its kicker and reference.
        textHeightBehavior: const TextHeightBehavior(
          applyHeightToFirstAscent: false,
          applyHeightToLastDescent: false,
        ),
      ),
    );
  }
}

/// A short status line under a control; [warn] for problems.
class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.warn = false});
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) =>
      Text(tr(text), style: meta(color: warn ? AppColors.accent700 : null));
}

/// A small numbered circle, for gratitude lines.
class NumberBadge extends StatelessWidget {
  const NumberBadge(this.n, {super.key});
  final int n;

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: AppColors.sage600, shape: BoxShape.circle),
    child: Text(
      '$n',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: AppColors.bg,
      ),
    ),
  );
}

/// A calm placeholder for a screen or card with nothing in it yet.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });
  final IconData icon;

  /// Plain English; translated here.
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.sage200,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 24, color: AppColors.sage900),
        ),
        const SizedBox(height: 14),
        Text(tr(title), textAlign: TextAlign.center, style: titleStyle()),
        const SizedBox(height: 6),
        Text(
          tr(body),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: AppColors.neutral700),
        ),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ],
    ),
  );
}
