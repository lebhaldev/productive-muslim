import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../app/theme.dart';
import '../data/app_lock.dart';
import '../l10n/strings.dart';

/// Shown instead of the journal or duas while the journal lock is on.
class LockedView extends ConsumerStatefulWidget {
  const LockedView({
    super.key,
    required this.title,
    required this.reason,
    this.unlockKey,
    this.subtitle = 'Use your fingerprint, face or screen lock to open it.',
  });
  final String title;
  final String subtitle;

  /// What Android's unlock prompt says.
  final String reason;
  final Key? unlockKey;

  @override
  ConsumerState<LockedView> createState() => _LockedViewState();
}

class _LockedViewState extends ConsumerState<LockedView> {
  bool _failed = false;
  bool _noScreenLock = false;

  Future<void> _unlock() async {
    final result = await ref.read(appLockProvider).unlock(widget.reason);
    if (!mounted) return;
    switch (result) {
      case UnlockResult.unlocked:
        ref.read(journalUnlockedProvider.notifier).set(true);
      case UnlockResult.failed:
        setState(() => _failed = true);
      case UnlockResult.noScreenLock:
        setState(() => _noScreenLock = true);
    }
  }

  /// Without a screen lock the journal can't be checked, so the lock would
  /// be a dead end: let the owner turn it off instead.
  Future<void> _turnOff() async {
    await ref.read(databaseProvider).putSetting('journalLock', 'false');
    ref.read(journalUnlockedProvider.notifier).set(false);
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: AppColors.sage200,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.lock_outline,
                size: 34,
                color: AppColors.sage900,
              ),
            ),
            const SizedBox(height: 12),
            Text(widget.title, textAlign: TextAlign.center, style: heading(22)),
            const SizedBox(height: 6),
            Text(
              widget.subtitle,
              textAlign: TextAlign.center,
              style: meta(size: 13),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: widget.unlockKey,
              onPressed: _unlock,
              icon: const Icon(Icons.fingerprint),
              label: const Tr('Unlock'),
            ),
            if (_noScreenLock) ...[
              const SizedBox(height: 12),
              Tr(
                'This phone has no screen lock now, so Nurday cannot check '
                "it's you. Set up a screen lock in Android settings, or turn "
                'the journal lock off. Your entries stay on this phone.',
                key: const Key('no-screen-lock'),
                textAlign: TextAlign.center,
                style: meta(size: 13, color: AppColors.accent700),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('journal-lock-off'),
                onPressed: _turnOff,
                child: const Tr('Turn off journal lock'),
              ),
            ] else if (_failed) ...[
              const SizedBox(height: 8),
              Tr(
                'Not unlocked. Try again.',
                style: meta(color: AppColors.accent700),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
