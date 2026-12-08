import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/undo_snackbar.dart';
import '../home/widgets/activity_actions.dart';
import 'day_ritual.dart';

/// Rows shown per section before "and n more".
const _cap = 4;

String _plural(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// The evening review: 30 seconds to see what got done, carry what is left
/// to tomorrow, and answer today's promises. Every change has Undo.
class DayReviewScreen extends ConsumerStatefulWidget {
  const DayReviewScreen({super.key});

  @override
  ConsumerState<DayReviewScreen> createState() => _DayReviewScreenState();
}

class _DayReviewScreenState extends ConsumerState<DayReviewScreen> {
  bool _moving = false;

  DateTime get _tomorrow {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + 1);
  }

  Future<void> _toTomorrow(List<TodayActivityItem> items) async {
    if (_moving) return;
    setState(() => _moving = true);
    AscentHaptics.lightImpact();
    final dao = ref.read(taskDaoProvider);
    try {
      final moved = await dao.moveManyToDay([
        for (final a in items) a.linkedTaskId!,
      ], _tomorrow);
      if (!mounted || moved.isEmpty) return;
      showUndoSnackbar(
        context,
        message: moved.length == 1
            ? 'Moved to tomorrow'
            : '${moved.length} things moved to tomorrow',
        onUndo: () => dao.restorePlannedDays(moved),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not move. Nothing changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  Future<void> _promise(String id, String result) async {
    AscentHaptics.selectionClick();
    try {
      final service = ref.read(promiseServiceProvider);
      await service.checkIn(id, result);
      await service.syncNudge(id);
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not save that answer.');
      }
    }
  }

  void _close() {
    AscentHaptics.lightImpact();
    ref.read(ritualSeenProvider.notifier).mark(DayRitual.eveningReview);
    Navigator.of(context).maybePop();
  }

  Widget _heading(String text, AscentTokens t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, AppSpace.s24, 4, AppSpace.s8),
    child: Text(text, style: AscentTextStyles.section.copyWith(color: t.label)),
  );

  Widget _more(int n, AscentTokens t) => n <= 0
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(4, AppSpace.s8, 4, 0),
          child: Text(
            'and $n more',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
        );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = ref.watch(todayActivitiesProvider).value ?? const [];
    final water = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final promises = [
      for (final p in ref.watch(activePromisesProvider).value ?? const [])
        if (!p.progress.answeredToday) p,
    ];
    final review = reviewOf(items);
    final done = review.done, open = review.open;
    final bottom = MediaQuery.paddingOf(context).bottom;
    String time(TodayActivityItem a) => a.scheduledTime == null
        ? 'Any time'
        : DateFormat('h:mm a').format(a.scheduledTime!);

    return AscentBackdrop(
      child: AscentScaffold(
        title: 'Your day',
        backgroundColor: Colors.transparent,
        body: ListView(
          key: const ValueKey('day_review_list'),
          padding: EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s8,
            AppSpace.s16,
            AppSpace.s24 + bottom,
          ),
          children: [
            Text(
              DateFormat('EEEE d MMMM').format(DateTime.now()),
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: AppSpace.s4),
            Text(
              done.isEmpty
                  ? 'A quiet day. That counts too.'
                  : 'You finished ${_plural(done.length, 'thing')}',
              key: const ValueKey('day_review_headline'),
              style: AscentTextStyles.greeting.copyWith(color: t.label),
            ),
            if (water > 0) ...[
              const SizedBox(height: AppSpace.s4),
              Text(
                '${NumberFormat.decimalPattern().format(water)} ml water',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],

            if (done.isNotEmpty) ...[
              _heading('Done', t),
              GroupedList(
                rows: [
                  for (final a in done.take(_cap))
                    GroupedRow(
                      leading: GroupedRow.tile(
                        context,
                        AppIcons.check,
                        color: t.success,
                      ),
                      title: a.title,
                      subtitle: time(a),
                    ),
                ],
              ),
              _more(done.length - _cap, t),
            ],

            if (open.isNotEmpty) ...[
              _heading('Still open', t),
              GroupedList(
                rows: [
                  for (final a in open.take(_cap))
                    GroupedRow(
                      key: ValueKey('day_review_open_${a.id}'),
                      title: a.title,
                      subtitle: time(a),
                      below: Padding(
                        padding: const EdgeInsets.only(top: AppSpace.s8),
                        child: Wrap(
                          spacing: AppSpace.s8,
                          runSpacing: AppSpace.s8,
                          children: [
                            AscentSmallButton.ghost(
                              label: 'Done',
                              onPressed: () =>
                                  completeActivityWithUndo(context, ref, a),
                            ),
                            AscentSmallButton.ghost(
                              label: 'Tomorrow',
                              onPressed: () => _toTomorrow([a]),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              _more(open.length - _cap, t),
              const SizedBox(height: AppSpace.s12),
              AscentButton.tonal(
                key: const ValueKey('day_review_move_all'),
                label: open.length == 1
                    ? 'Move it to tomorrow'
                    : 'Move all ${open.length} to tomorrow',
                icon: AppIcons.nextPlan,
                expanded: true,
                loading: _moving,
                onPressed: () => _toTomorrow(open),
              ),
            ],

            if (promises.isNotEmpty) ...[
              _heading('Your promises', t),
              GroupedList(
                rows: [
                  for (final p in promises)
                    GroupedRow(
                      key: ValueKey('day_review_promise_${p.id}'),
                      leading: GroupedRow.tile(
                        context,
                        AppIcons.handshake,
                        color: t.action,
                      ),
                      title: p.title,
                      subtitle: 'Did you keep it today?',
                      below: Padding(
                        padding: const EdgeInsets.only(top: AppSpace.s8),
                        child: Wrap(
                          spacing: AppSpace.s8,
                          runSpacing: AppSpace.s8,
                          children: [
                            AscentSmallButton.filled(
                              label: 'Kept it',
                              onPressed: () => _promise(p.id, 'kept'),
                            ),
                            AscentSmallButton.ghost(
                              label: 'Not today',
                              onPressed: () => _promise(p.id, 'missed'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],

            const SizedBox(height: AppSpace.s32),
            AscentButton.primary(
              key: const ValueKey('day_review_close'),
              label: 'Close the day',
              expanded: true,
              onPressed: _close,
            ),
            // Sunday evening: the week is done, so offer the summary.
            if (DateTime.now().weekday == DateTime.sunday) ...[
              const SizedBox(height: AppSpace.s8),
              AscentButton.ghost(
                key: const ValueKey('day_review_week'),
                label: 'See your week',
                expanded: true,
                onPressed: () => context.push('/week'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
