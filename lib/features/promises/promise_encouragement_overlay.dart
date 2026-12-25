import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/ascent_button.dart';

/// Occasional full-screen freeze & encouraging center popup on app open.
/// Shows ONLY the safe code word (never exposes a locked promise text!).
Future<void> maybeShowPromiseEncouragementPopup(
  BuildContext context,
  WidgetRef ref,
) async {
  if (!context.mounted) return;
  final store = ref.read(promiseMetaStoreProvider);
  final now = DateTime.now();
  if (!store.shouldShowEncouragement(now)) return;

  final active = ref.read(activePromisesProvider).value;
  if (active == null || active.isEmpty) return;

  final eligible = active
      .where((p) => store.read(p.id).encouragementEnabled)
      .toList();
  if (eligible.isEmpty) return;

  final chosen = eligible[now.day % eligible.length];
  final meta = store.read(chosen.id);
  final label = safePromiseLabel(chosen, meta);
  final message = pickEncouragementLine(
    now.day + now.hour,
    tone: meta.encouragementTone,
  );

  await store.markEncouragementShown(now);
  if (!context.mounted) return;
  AscentHaptics.lightImpact();

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (dialogCtx, _, _) {
      final t = dialogCtx.tokens;
      return PopScope(
        canPop: true,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.s24),
              child: Material(
                color: t.surface,
                borderRadius: BorderRadius.circular(28),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: t.commit.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '◈  ${label.toUpperCase()}',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.commit,
                          fontSize: 11.5,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        chosen.progress.length == null
                            ? 'Day ${chosen.progress.dayNumber}'
                            : 'Day ${chosen.progress.dayNumber} of ${chosen.progress.length}',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                          fontSize: 12.2,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.thought.copyWith(
                          color: t.label,
                          fontSize: 17.5,
                          height: 1.48,
                        ),
                      ),
                      const SizedBox(height: 24),
                      AscentButton.primary(
                        key: const ValueKey('promise_popup_hold'),
                        label: 'Hold steady',
                        expanded: true,
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: () {
                          Navigator.of(dialogCtx).pop();
                          context.open('/promises');
                        },
                        child: Text(
                          'Open promises',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}
