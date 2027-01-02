import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/planning/auto_scheduler.dart';
import '../../../core/planning/day_planner_provider.dart';
import '../../../core/planning/planner_models.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'charts/day_horizon_bar.dart';

/// Translucent Harbor Navy co-planner preview card rendered **inline inside
/// Buddy (Riya)** when you ask to plan your day or tomorrow — zero forced
/// blank-pad redirect!
class BuddyInlinePlanCard extends ConsumerWidget {
  const BuddyInlinePlanCard({
    super.key,
    required this.request,
    required this.onDismiss,
  });

  final String request;
  final VoidCallback onDismiss;

  bool get _isTomorrow => request.toLowerCase().contains('tomorrow');
  bool get _isLight => request.toLowerCase().contains('light');
  int get _focusMinutes {
    final m = RegExp(
      r'(\d+)\s*(?:h|hr|hour)',
      caseSensitive: false,
    ).firstMatch(request);
    if (m != null) {
      final hrs = int.tryParse(m.group(1)!) ?? 1;
      return (hrs.clamp(1, 4)) * 60;
    }
    return _isLight ? 60 : 90;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final targetDay = DateTime(
      now.year,
      now.month,
      now.day + (_isTomorrow ? 1 : 0),
    );
    final snapAsync = ref.watch(dayPlannerSnapshotProvider(targetDay));
    final snap = snapAsync.value;
    final top = dark
        ? CalmBluePalette.darkSummaryTop
        : CalmBluePalette.summaryTop;
    final bot = dark
        ? CalmBluePalette.darkSummaryBottom
        : CalmBluePalette.summaryBottom;
    const ink = CalmBluePalette.summaryInk;
    const muted = CalmBluePalette.summaryMuted;

    final slot = snap == null
        ? null
        : suggestBestSlot(
            durationMinutes: _focusMinutes,
            busyBlocks: snap.schedule.busyBlocks,
            meals: snap.meals,
            prefs: snap.prefs,
            earliestMinute: _isTomorrow ? 0 : (now.hour * 60 + now.minute + 15),
            preferHighEnergy: true,
          );

    final startMin = slot?.startMinute ?? 9 * 60 + 30;
    final focusTitle = _isLight ? 'Light focus session' : 'Deep focus block';

    return Container(
      key: const ValueKey('buddy_inline_plan_card'),
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bot],
        ),
        border: Border.all(color: ink.withValues(alpha: 0.14)),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: top.withValues(alpha: 0.22),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                AppIcons.autoAwesome,
                size: 15,
                color: CalmBluePalette.glassStatusReady,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _isTomorrow ? 'TOMORROW · DRAFT PLAN' : 'TODAY · DRAFT PLAN',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: muted,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              IconButton(
                onPressed: onDismiss,
                icon: Icon(AppIcons.close, size: 17, color: muted),
                tooltip: 'Dismiss draft',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              ),
            ],
          ),
          Text(
            _isLight
                ? 'Gentle day with ${formatDurationCompact(_focusMinutes)} focus'
                : 'Balanced draft with ${formatDurationCompact(_focusMinutes)} focus',
            style: AscentTextStyles.cardTitle.copyWith(
              color: ink,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 10),
          if (snap != null) ...[
            DayHorizonBar(
              balance: snap.balance,
              isToday: !_isTomorrow,
              now: now,
            ),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: ink.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ink.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                Text(
                  formatMinuteOfDay(startMin),
                  style: AscentTextStyles.tabular(AscentTextStyles.meta)
                      .copyWith(
                        color: CalmBluePalette.glassStatusReady,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$focusTitle · ${formatDurationCompact(_focusMinutes)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(
                      color: ink,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (snap != null && snap.meals.any((m) => m.enabled)) ...[
            const SizedBox(height: 7),
            Text(
              'Meals anchored · ${snap.meals.where((m) => m.enabled).length} scheduled · Care times protected',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: muted,
                fontSize: 11.5,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('buddy_inline_plan_apply'),
                  onPressed: () async {
                    final db = ref.read(databaseProvider);
                    final plannedAt = DateTime(
                      targetDay.year,
                      targetDay.month,
                      targetDay.day,
                      startMin ~/ 60,
                      startMin % 60,
                    );
                    final newId = await db
                        .into(db.taskTable)
                        .insert(
                          TaskTableCompanion.insert(
                            title: focusTitle,
                            plannedDate: Value(plannedAt),
                            estimatedMinutes: Value(_focusMinutes),
                          ),
                        );
                    AscentHaptics.lightImpact();
                    onDismiss();
                    if (!context.mounted) return;
                    AscentSnackBar.undo(
                      context,
                      message:
                          'Added $focusTitle at ${formatMinuteOfDay(startMin)}',
                      onUndo: () async {
                        await (db.delete(
                          db.taskTable,
                        )..where((t) => t.id.equals(newId))).go();
                      },
                    );
                  },
                  icon: const Icon(AppIcons.check, size: 16),
                  label: const Text('Apply'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: top,
                    minimumSize: const Size(44, 42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('buddy_inline_plan_customize'),
                onPressed: () {
                  onDismiss();
                  context.push('/your-plans');
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: ink,
                  side: BorderSide(color: ink.withValues(alpha: 0.35)),
                  minimumSize: const Size(44, 42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'Customize',
                  style: AscentTextStyles.label.copyWith(color: ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
