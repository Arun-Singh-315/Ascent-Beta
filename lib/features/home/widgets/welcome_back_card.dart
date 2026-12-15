import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/undo_snackbar.dart';
import '../../buddy/plan_pad_screen.dart' show openPlanPad;
import '../../medicine/missed_doses.dart' show missedDosesProvider;
import '../v7/home_region.dart';

/// The to-dos that slipped while the person was away: overdue, not done,
/// not medicine (doses are counted on their own).
List<TodayActivityItem> missedThings(List<TodayActivityItem> items) => [
  for (final a in items)
    if (a.isOverdue &&
        a.status != TodayActivityStatus.done &&
        a.sourceType != 'medicine')
      a,
];

/// "3 days away · 11 things waiting", or null when nothing waits.
String? welcomeBackLine({
  required int days,
  required int things,
  required int doses,
}) {
  final waiting = things + doses;
  if (waiting == 0) return null;
  final away = days == 1 ? '1 day away' : '$days days away';
  return '$away · $waiting ${waiting == 1 ? 'thing' : 'things'} waiting';
}

/// After two or more days away, what was missed folds into this one card
/// at the top of Home (Arun's call, 15 Dec 2026): a count and a Show
/// button, never the whole backlog. Opened, it counts what is waiting by
/// kind and offers four ways forward. Nothing here deletes anything:
/// "Let them go" moves to-dos to Someday with Undo, and medicine is never
/// let go silently.
class WelcomeBackCard extends ConsumerStatefulWidget {
  const WelcomeBackCard({
    super.key,
    required this.days,
    required this.name,
    required this.onClose,
  });

  final int days;
  final String name;
  final VoidCallback onClose;

  @override
  ConsumerState<WelcomeBackCard> createState() => _WelcomeBackCardState();
}

class _WelcomeBackCardState extends ConsumerState<WelcomeBackCard> {
  bool _open = false;
  bool _busy = false;

  Iterable<int> _movable(List<TodayActivityItem> things) => [
    for (final a in things)
      if (a.linkedTaskId != null && !a.isDailyStanding) a.linkedTaskId!,
  ];

  Future<void> _run(
    Future<Map<int, DateTime>> Function() action,
    String Function(int n) message,
    Future<void> Function(Map<int, DateTime>) undo,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    AscentHaptics.lightImpact();
    try {
      final moved = await action();
      if (!mounted || moved.isEmpty) return;
      showUndoSnackbar(
        context,
        message: message(moved.length),
        onUndo: () => undo(moved),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Nothing changed. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = ref.watch(todayActivitiesProvider).value ?? const [];
    final things = missedThings(items);
    final doses = ref.watch(missedDosesProvider).value?.length ?? 0;
    final line = welcomeBackLine(
      days: widget.days,
      things: things.length,
      doses: doses,
    );
    if (line == null) return const SizedBox.shrink();
    final ids = _movable(things);
    final today = DateUtils.dateOnly(DateTime.now());
    final name = widget.name.trim();

    return HomeRegion(
      key: const ValueKey('home_welcome_back'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Welcome back' : 'Welcome back, $name',
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    const SizedBox(height: AppSpace.s2),
                    Text(
                      line,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              AscentSmallButton.ghost(
                key: const ValueKey('home_welcome_back_toggle'),
                label: _open ? 'Hide' : 'Show',
                semanticLabel: _open
                    ? 'Hide what was missed'
                    : 'Show what was missed',
                onPressed: () {
                  AscentHaptics.selectionClick();
                  setState(() => _open = !_open);
                },
              ),
              IconButton(
                key: const ValueKey('home_welcome_back_close'),
                tooltip: 'Close',
                icon: Icon(AppIcons.close, size: 18, color: t.labelTertiary),
                onPressed: widget.onClose,
              ),
            ],
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpace.s8),
                      if (things.isNotEmpty)
                        _KindRow(
                          key: const ValueKey('home_welcome_back_things'),
                          title: 'Things',
                          detail: '${things.length} missed',
                          onOpen: () => context.open('/things'),
                        ),
                      if (doses > 0)
                        _KindRow(
                          key: const ValueKey('home_welcome_back_doses'),
                          title: 'Medicine',
                          detail:
                              '$doses ${doses == 1 ? 'dose' : 'doses'} not marked',
                          urgent: true,
                          onOpen: () => context.open('/medicine'),
                        ),
                      const SizedBox(height: AppSpace.s12),
                      Text(
                        'What would you like to do?',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpace.s8),
                      Wrap(
                        spacing: AppSpace.s8,
                        runSpacing: AppSpace.s8,
                        children: [
                          AscentSmallButton.ghost(
                            key: const ValueKey('home_welcome_back_catch_up'),
                            label: 'Plan a catch-up',
                            onPressed: () => openPlanPad(
                              context,
                              things.map((a) => a.title).join('\n'),
                            ),
                          ),
                          if (ids.isNotEmpty) ...[
                            AscentSmallButton.ghost(
                              key: const ValueKey('home_welcome_back_move'),
                              label: 'Move all to today',
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => ref
                                          .read(taskDaoProvider)
                                          .moveManyToDay(ids, today),
                                      (n) =>
                                          'Moved $n ${n == 1 ? 'thing' : 'things'} to today',
                                      ref.read(taskDaoProvider).restorePlannedDays,
                                    ),
                            ),
                            AscentSmallButton.ghost(
                              key: const ValueKey('home_welcome_back_let_go'),
                              label: 'Let them go',
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => ref
                                          .read(taskDaoProvider)
                                          .letGoMany(ids),
                                      (n) =>
                                          'Moved $n ${n == 1 ? 'thing' : 'things'} to Someday',
                                      ref.read(taskDaoProvider).restoreExactDates,
                                    ),
                            ),
                          ],
                          AscentSmallButton.ghost(
                            key: const ValueKey('home_welcome_back_one_by_one'),
                            label: 'Go one by one',
                            onPressed: () => context.open('/things'),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// One kind of missed item with its count; the whole row opens its screen.
class _KindRow extends StatelessWidget {
  const _KindRow({
    super.key,
    required this.title,
    required this.detail,
    required this.onOpen,
    this.urgent = false,
  });

  final String title;
  final String detail;
  final VoidCallback onOpen;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: '$title, $detail. Open',
      child: InkWell(
        onTap: onOpen,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.lineFaint)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AscentTextStyles.row.copyWith(color: t.label),
                ),
              ),
              Text(
                detail,
                style: AscentTextStyles.meta.copyWith(
                  color: urgent ? t.warning : t.labelSecondary,
                ),
              ),
              const SizedBox(width: AppSpace.s4),
              Icon(AppIcons.chevronRight, size: 16, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
