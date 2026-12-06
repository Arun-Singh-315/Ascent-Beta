import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../core/providers/database_provider.dart';
import '../../core/tidy/tidy_up.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/undo_snackbar.dart';

final tidyServiceProvider = Provider<TidyService>(
  (ref) => TidyService(ref.watch(databaseProvider)),
);

/// What could be tidied right now. Read once per visit; actions refresh it.
final tidySuggestionsProvider =
    FutureProvider.autoDispose<List<TidySuggestion>>(
      (ref) => ref.watch(tidyServiceProvider).suggestions(),
    );

/// Tidy up: Ascent points out clutter (late piles, old reminders, names
/// typed twice) and offers a one-tap fix with Undo. It never changes
/// anything on its own.
class TidyUpScreen extends ConsumerWidget {
  const TidyUpScreen({super.key});

  static IconData _icon(TidyKind k) => switch (k) {
    TidyKind.lateTodos => AppIcons.eventBusy,
    TidyKind.oldReminders => AppIcons.notificationsOff,
    TidyKind.lookAlikeMedicines => AppIcons.medication,
    TidyKind.lookAlikePlaces => AppIcons.place,
  };

  static Color _tint(BuildContext context, TidyKind k) {
    final t = context.tokens;
    return switch (k) {
      TidyKind.lateTodos => t.warning,
      TidyKind.oldReminders => t.action,
      TidyKind.lookAlikeMedicines => PillarTints.live,
      TidyKind.lookAlikePlaces => PillarTints.plan,
    };
  }

  static String _done(TidySuggestion s) => switch (s.kind) {
    TidyKind.lateTodos =>
      s.ids.length == 1
          ? 'Moved to Someday'
          : '${s.ids.length} to-dos moved to Someday',
    TidyKind.oldReminders =>
      s.ids.length == 1
          ? 'Old reminder cleared'
          : '${s.ids.length} old reminders cleared',
    TidyKind.lookAlikePlaces => 'Now “${s.names[0]}”',
    TidyKind.lookAlikeMedicines => '',
  };

  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    TidySuggestion s,
  ) async {
    if (s.route != null) {
      HapticFeedback.selectionClick();
      context.push(s.route!);
      return;
    }
    HapticFeedback.lightImpact();
    try {
      final undo = await ref.read(tidyServiceProvider).apply(s);
      ref.invalidate(tidySuggestionsProvider);
      if (!context.mounted) return;
      showUndoSnackbar(
        context,
        message: _done(s),
        onUndo: () async {
          await undo();
          ref.invalidate(tidySuggestionsProvider);
        },
      );
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not tidy this up.');
      }
    }
  }

  Future<void> _notNow(WidgetRef ref, TidySuggestion s) async {
    HapticFeedback.selectionClick();
    await ref.read(tidyServiceProvider).notNow(s);
    ref.invalidate(tidySuggestionsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(tidySuggestionsProvider);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return AscentBackdrop(
      child: AscentScaffold(
        title: 'Tidy up',
        backgroundColor: Colors.transparent,
        body: list.when(
          loading: () => const ListSkeleton(),
          error: (_, _) => const Center(
            child: EmptyState(
              icon: AppIcons.autoFixHigh,
              title: 'Could not check right now',
              subtitle: 'Your data is fine. Try again in a moment.',
            ),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const Center(
                child: EmptyState(
                  key: ValueKey('tidy_all_clear'),
                  icon: AppIcons.autoFixHigh,
                  title: 'All tidy',
                  subtitle:
                      'Ascent checks for late piles, old reminders and '
                      'names typed twice, and suggests fixes here.',
                ),
              );
            }
            return ListView.separated(
              key: const ValueKey('tidy_list'),
              padding: EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s8,
                AppSpace.s16,
                AppSpace.s24 + bottom,
              ),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpace.s12),
              itemBuilder: (context, i) {
                final s = items[i];
                return GroupedList(
                  rows: [
                    GroupedRow(
                      key: ValueKey('tidy_${s.key}'),
                      leading: GroupedRow.tile(
                        context,
                        _icon(s.kind),
                        color: _tint(context, s.kind),
                      ),
                      title: s.title,
                      subtitle: s.detail,
                      below: Padding(
                        padding: const EdgeInsets.only(top: AppSpace.s8),
                        child: Wrap(
                          spacing: AppSpace.s8,
                          runSpacing: AppSpace.s8,
                          children: [
                            AscentSmallButton.filled(
                              key: ValueKey('tidy_apply_${s.key}'),
                              label: s.action,
                              onPressed: () => _apply(context, ref, s),
                            ),
                            AscentSmallButton.ghost(
                              key: ValueKey('tidy_not_now_${s.key}'),
                              label: 'Not now',
                              onPressed: () => _notNow(ref, s),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
