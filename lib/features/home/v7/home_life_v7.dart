import '../../../core/services/haptics.dart';
import 'home_empty.dart';
import '../../money/add_transaction_sheet.dart';
import '../../money/money_activity.dart' show money;
import '../../money/money_leaving.dart';
import '../../money/money_more_screens.dart' show MoneySubscriptionsScreen;
import '../../money/money_motion.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/streak/study_streak_provider.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/motion/ascent_motion.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../hydration/hydration_pace.dart';
import '../../hydration/liquid_vessel.dart';
import '../../medicine/care_forms.dart' show carePlansProvider;
import '../../../core/medicine/medicine_moments.dart' show momentSummary;
import '../../../shared/widgets/ascent_tick.dart';
import '../../medicine/medicine_today.dart' show DoseState, doseState, dueDoses;
import '../../nourish/nourish_models.dart';
import '../../nourish/nourish_providers.dart';
import '../model/home_day.dart' show DayPeriod, dayPeriodAt;
import '../model/life_rows.dart';
import 'home_airy.dart';
import 'home_region.dart';

/// Current day period for [HomeLifeSection] ordering and eyebrow hint.
/// Kept independent of DB streams so Home life cards stay fast and isolated.
final homeLifePeriodProvider = Provider<DayPeriod>(
  (ref) => dayPeriodAt(DateTime.now()),
);

enum HomeLifePanelKind { care, water, money, focus, nourish }

/// Quiet period caption displayed beside the `DAILY PULSE` eyebrow.
String homeLifePeriodHint(DayPeriod period) => switch (period) {
  DayPeriod.morning => 'Morning focus',
  DayPeriod.afternoon => 'Midday rhythm',
  DayPeriod.evening => 'Evening wrap',
  DayPeriod.night => 'Wind down',
};

/// Adaptive panel order based on [period], keeping active due Care doses first.
List<HomeLifePanelKind> homeLifePanelOrder(
  DayPeriod period, {
  bool careDue = false,
}) {
  final base = switch (period) {
    DayPeriod.morning => const [
      HomeLifePanelKind.care,
      HomeLifePanelKind.water,
      HomeLifePanelKind.nourish,
      HomeLifePanelKind.focus,
      HomeLifePanelKind.money,
    ],
    DayPeriod.afternoon => const [
      HomeLifePanelKind.focus,
      HomeLifePanelKind.water,
      HomeLifePanelKind.money,
      HomeLifePanelKind.care,
      HomeLifePanelKind.nourish,
    ],
    DayPeriod.evening => const [
      HomeLifePanelKind.care,
      HomeLifePanelKind.money,
      HomeLifePanelKind.water,
      HomeLifePanelKind.nourish,
      HomeLifePanelKind.focus,
    ],
    DayPeriod.night => const [
      HomeLifePanelKind.care,
      HomeLifePanelKind.water,
      HomeLifePanelKind.money,
      HomeLifePanelKind.nourish,
      HomeLifePanelKind.focus,
    ],
  };
  if (!careDue || base.first == HomeLifePanelKind.care) return base;
  return [
    HomeLifePanelKind.care,
    for (final k in base)
      if (k != HomeLifePanelKind.care) k,
  ];
}

final homeLifeSessionsProvider = StreamProvider.autoDispose<List<TimeSession>>((
  ref,
) {
  final now = DateTime.now();
  return ref
      .watch(timeSessionDaoProvider)
      .watchSessionsForDate(DateTime(now.year, now.month, now.day));
});

String _clock(DateTime t) => DateFormat('h:mm a').format(t);

String _slot(String slot) {
  final p = slot.split(':');
  if (p.length != 2) return slot;
  return _clock(
    DateTime(2000, 1, 1, int.tryParse(p[0]) ?? 0, int.tryParse(p[1]) ?? 0),
  );
}

/// Home Data Bento: opens with a rich, glanceable **Daily Pulse** visual
/// snapshot (2×2 bespoke micro-widgets: Water vessel, Focus dial, Money burn,
/// Care/Nourish ring) followed by direct, unburied suite cards — zero hidden
/// toggles and zero double-nested wireframe `HomeGroup` boxes.
class HomeLifeSection extends ConsumerWidget {
  const HomeLifeSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(unlockedFeaturesProvider);
    final care = on.contains(AscentFeature.care);
    final nourish = on.contains(AscentFeature.nourish);
    final focus = on.contains(AscentFeature.focus);
    final money = on.contains(AscentFeature.money);
    if (!care && !nourish && !focus && !money) return const SizedBox.shrink();

    final period = ref.watch(homeLifePeriodProvider);
    final now = DateTime.now();
    final careDue =
        care &&
        dueDoses(
          ref.watch(todayMedicineLogsStreamProvider).value ?? const [],
          now,
        ).isNotEmpty;
    final order = homeLifePanelOrder(period, careDue: careDue);

    Widget? panelFor(HomeLifePanelKind kind) => switch (kind) {
      HomeLifePanelKind.care when care => const KeyedSubtree(
        key: ValueKey('home_care_card'),
        child: _MedicinePanel(),
      ),
      HomeLifePanelKind.water when nourish => const KeyedSubtree(
        key: ValueKey('home_nourish_card'),
        child: _WaterPanel(),
      ),
      HomeLifePanelKind.money when money => const KeyedSubtree(
        key: ValueKey('home_work_card'),
        child: _MoneyPanel(),
      ),
      HomeLifePanelKind.focus when focus => const _FocusPanel(),
      HomeLifePanelKind.nourish when nourish => const _NourishPanel(),
      _ => null,
    };

    final orderedPanels = [for (final k in order) ?panelFor(k)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DailyPulseBento(
          period: period,
          showCare: care,
          showNourish: nourish,
          showFocus: focus,
          showMoney: money,
        ),
        for (final (i, panel) in orderedPanels.indexed)
          AscentEntrance(index: i + 2, child: panel),
      ],
    );
  }
}

/// Executive 2×2 **Daily Pulse** snapshot showing live visual data and direct
/// 1-tap actions for every active pillar right on Home — never buried behind
/// segmented tabs.
class _DailyPulseBento extends ConsumerWidget {
  const _DailyPulseBento({
    required this.period,
    required this.showCare,
    required this.showNourish,
    required this.showFocus,
    required this.showMoney,
  });

  final DayPeriod period;
  final bool showCare;
  final bool showNourish;
  final bool showFocus;
  final bool showMoney;

  Future<void> _quickWater(BuildContext context, WidgetRef ref) async {
    AscentHaptics.lightImpact();
    final dao = ref.read(waterDaoProvider);
    try {
      final id = await dao.addWater(250);
      if (!context.mounted) return;
      AscentSnackBar.show(
        context,
        message: '250 ml water logged',
        actionLabel: 'Undo',
        onAction: () => dao.deleteWater(id),
      );
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not log water.');
      }
    }
  }

  Future<void> _quickTakeDue(
    BuildContext context,
    WidgetRef ref,
    List<MedicineLog> due,
  ) async {
    if (due.isEmpty) return;
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    final ids = [for (final d in due) d.id];
    await service.setDoses(ids, true);
    if (!context.mounted) return;
    AscentSnackBar.show(
      context,
      message: ids.length == 1 ? 'Dose taken' : '${ids.length} doses taken',
      actionLabel: 'Undo',
      onAction: () => service.setDoses(ids, false),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final now = DateTime.now();
    final tiles = <Widget>[];

    if (showNourish) {
      final ml = ref.watch(todayWaterMlStreamProvider).value ?? 0;
      final goal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2000;
      final frac = goal <= 0 ? 0.0 : (ml / goal).clamp(0.0, 1.0);
      final met = goal > 0 && ml >= goal;
      tiles.add(
        _PulseTile(
          key: const ValueKey('pulse_water'),
          label: 'Water',
          value: ml == 0 ? '–' : '${litres(ml)} L',
          subtitle: met
              ? 'Goal hit'
              : '${(frac * 100).round()}% of ${litres(goal)} L',
          accent: met ? t.success : t.water,
          onTap: () => context.open('/hydration'),
          actionKey: const ValueKey('pulse_water_action'),
          actionLabel: '+250 ml',
          actionSemanticLabel: 'Log 250 ml of water',
          actionIcon: AppIcons.add,
          onAction: () => _quickWater(context, ref),
          visual: LiquidVessel(
            fill: frac,
            width: 26,
            height: 36,
            compact: true,
            goalMet: met,
            paceFraction: expectedWaterFraction(now),
          ),
        ),
      );
    }

    if (showFocus) {
      final min = ref.watch(studyStreakProvider).todaySeconds ~/ 60;
      const goal = 60;
      final frac = (min / goal).clamp(0.0, 1.0);
      final met = min >= goal;
      final tint = homeFocusTint(context);
      tiles.add(
        _PulseTile(
          key: const ValueKey('pulse_focus'),
          label: 'Focus',
          value: min == 0 ? '–' : '${min}m',
          subtitle: met ? 'Goal hit' : 'of $goal min',
          accent: met ? t.success : tint,
          onTap: () => context.open('/focus'),
          actionKey: const ValueKey('pulse_focus_action'),
          actionLabel: 'Start',
          actionSemanticLabel: 'Start focus session',
          actionIcon: AppIcons.playArrow,
          onAction: () => context.open('/focus'),
          visual: SizedBox(
            width: 34,
            height: 34,
            child: CustomPaint(
              painter: _RingPainter(
                value: frac,
                color: met ? t.success : tint,
                track: t.lineFaint,
              ),
            ),
          ),
        ),
      );
    }

    if (showMoney) {
      final month = ref.watch(currentMonthSpendingStreamProvider).value ?? 0;
      final budget = ref.watch(overallBudgetStreamProvider).value;
      final limit = budget != null && budget.monthlyLimit > 0
          ? budget.monthlyLimit
          : null;
      final over = limit != null && month > limit;
      final safe = limit != null && !over
          ? computeSafeToSpendPerDay(
              now: now,
              budgetLeftMinor: ((limit - month) * 100).round(),
            )
          : null;
      tiles.add(
        _PulseTile(
          key: const ValueKey('pulse_money'),
          label: 'Money',
          value: month == 0 ? '–' : rupees(month),
          subtitle: safe != null
              ? '${money(safe.perDayMinor)}/day safe'
              : over
              ? 'Over budget'
              : 'This month',
          accent: over ? t.danger : t.money,
          onTap: () => context.open('/money'),
          actionKey: const ValueKey('pulse_money_action'),
          actionLabel: 'Add spend',
          actionSemanticLabel: 'Add expense',
          actionIcon: AppIcons.add,
          onAction: () => AddTransactionSheet.show(context),
          visual: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: (over ? t.danger : t.money).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: AscentIcon(
              AscentGlyph.money,
              size: 16,
              color: over ? t.danger : t.money,
            ),
          ),
        ),
      );
    }

    if (showCare) {
      final doses =
          ref.watch(todayMedicineLogsStreamProvider).value ?? const [];
      final due = dueDoses(doses, now);
      final moments = <String, List<MedicineLog>>{};
      for (final d in doses) {
        (moments[d.timeSlot] ??= []).add(d);
      }
      final done = moments.values
          .where((l) => l.every((d) => d.isTaken))
          .length;
      final total = moments.length;
      final frac = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
      final allDone = total > 0 && done >= total;
      tiles.add(
        _PulseTile(
          key: const ValueKey('pulse_care'),
          label: 'Care Plan',
          value: total == 0 ? '–' : '$done/$total',
          subtitle: total == 0
              ? 'No doses'
              : allDone
              ? 'All taken'
              : due.isNotEmpty
              ? '${due.length} due now'
              : '${total - done} left',
          accent: allDone ? t.success : t.care,
          onTap: () => context.open('/medicine'),
          actionKey: due.isNotEmpty
              ? const ValueKey('pulse_care_action')
              : null,
          actionLabel: due.isNotEmpty
              ? (due.length == 1 ? 'Take' : 'Take (${due.length})')
              : null,
          actionSemanticLabel: due.isNotEmpty
              ? 'Take ${due.length} due ${due.length == 1 ? 'dose' : 'doses'}'
              : null,
          actionIcon: due.isNotEmpty ? AppIcons.check : null,
          onAction: due.isNotEmpty
              ? () => _quickTakeDue(context, ref, due)
              : null,
          visual: SizedBox(
            width: 34,
            height: 34,
            child: CustomPaint(
              painter: _RingPainter(
                value: frac,
                color: allDone ? t.success : t.care,
                track: t.lineFaint,
              ),
            ),
          ),
        ),
      );
    } else if (showNourish) {
      final habits =
          ref.watch(nourishHabitsProvider).value ?? const <NourishHabit>[];
      final logs =
          ref.watch(todayNourishLogsProvider).value ?? const <NourishLog>[];
      final scheduled = habits
          .where((h) => h.isActive && isHabitScheduledOn(h, now.weekday))
          .toList();
      final loggedIds = {
        for (final l in logs)
          if (l.habitId != null) l.habitId!,
      };
      final done = scheduled.where((h) => loggedIds.contains(h.id)).length;
      final total = scheduled.length;
      final frac = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
      tiles.add(
        _PulseTile(
          key: const ValueKey('pulse_nourish'),
          label: 'Nourish',
          value: total == 0 ? '${logs.length}' : '$done/$total',
          subtitle: total == 0 ? 'Logged' : 'Habits',
          accent: t.success,
          onTap: () => context.open('/nourish'),
          actionKey: const ValueKey('pulse_nourish_action'),
          actionLabel: 'Log',
          actionSemanticLabel: 'Open Nourish to log',
          actionIcon: AppIcons.add,
          onAction: () => context.open('/nourish'),
          visual: SizedBox(
            width: 34,
            height: 34,
            child: CustomPaint(
              painter: _RingPainter(
                value: frac,
                color: t.success,
                track: t.lineFaint,
              ),
            ),
          ),
        ),
      );
    }

    if (tiles.isEmpty) return const SizedBox.shrink();

    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 10));
      rows.add(
        AscentEntrance(
          index: i ~/ 2,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 10),
                if (i + 1 < tiles.length)
                  Expanded(child: tiles[i + 1])
                else
                  const Spacer(),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      key: const ValueKey('home_daily_pulse'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, right: 2, bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'DAILY PULSE',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelSecondary,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    homeLifePeriodHint(period),
                    key: const ValueKey('home_period_hint'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ...rows,
        ],
      ),
    );
  }
}

class _PulseTile extends StatelessWidget {
  const _PulseTile({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accent,
    required this.visual,
    required this.onTap,
    this.actionKey,
    this.actionLabel,
    this.actionSemanticLabel,
    this.actionIcon,
    this.onAction,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color accent;
  final Widget visual;
  final VoidCallback onTap;
  final Key? actionKey;
  final String? actionLabel;
  final String? actionSemanticLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasAction = actionLabel != null && onAction != null;
    return AscentTonalCard(
      radius: 18,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          InkWell(
            borderRadius: hasAction
                ? const BorderRadius.vertical(top: Radius.circular(18))
                : BorderRadius.circular(18),
            onTap: () {
              AscentHaptics.selectionClick();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
              child: Row(
                children: [
                  visual,
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              AscentTextStyles.tabular(
                                AscentTextStyles.value,
                              ).copyWith(
                                color: value == '–' ? t.labelTertiary : t.label,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                height: 1.12,
                              ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (hasAction)
            Semantics(
              button: true,
              label: actionSemanticLabel ?? actionLabel,
              excludeSemantics: true,
              child: InkWell(
                key: actionKey,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(18),
                ),
                onTap: () {
                  AscentHaptics.selectionClick();
                  onAction!();
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.08),
                    border: Border(
                      top: BorderSide(color: t.lineFaint, width: 1),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (actionIcon != null) ...[
                        Icon(actionIcon, size: 14, color: accent),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          actionLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: accent,
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Frame ------------------------------------------------------------------------

/// A Life panel: the soft section surface with a whisper of the feature's
/// colour, its edge tinted the same way.
class _Panel extends StatelessWidget {
  const _Panel({required this.id, required this.color, required this.child});
  final String id;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey('home_life_$id'),
    // The same frame as every Home section; the feature colour lives only
    // in the panel's icon tile, so Home reads as one calm page.
    child: HomeRegion(tight: true, child: child),
  );
}

/// Glyph tile, name and an optional quiet line on the right; the whole row
/// opens the feature.
class _PanelTitle extends StatelessWidget {
  const _PanelTitle({
    required this.glyph,
    required this.color,
    required this.title,
    required this.route,
    this.trailing,
  });
  final AscentGlyph glyph;
  final Color color;
  final String title, route;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: 'Open $title',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.open(route),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              HomeOutlineIcon(glyph: glyph),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.section.copyWith(
                    color: t.label,
                    fontSize: 17,
                  ),
                ),
              ),
              if (trailing != null)
                Flexible(
                  flex: 2,
                  child: Text(
                    trailing!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              AscentIcon(AscentGlyph.chevron, size: 14, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big number with its unit ("1.8" " / 2.5 L"), shrinking to fit.
class _Big extends StatelessWidget {
  const _Big({required this.value, required this.unit, required this.color});
  final String value, unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: value,
              style: AscentTextStyles.heroNumber.copyWith(
                color: value == '–' ? t.labelTertiary : color,
              ),
            ),
            TextSpan(
              text: unit,
              style: AscentTextStyles.row.copyWith(
                color: t.labelTertiary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, {this.color, this.bold = false});
  final String text;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AscentTextStyles.meta.copyWith(
      color: color ?? context.tokens.labelSecondary,
      fontWeight: bold ? FontWeight.w600 : null,
      fontSize: 14,
    ),
  );
}

// Water ------------------------------------------------------------------------

class _WaterPanel extends ConsumerStatefulWidget {
  const _WaterPanel();

  @override
  ConsumerState<_WaterPanel> createState() => _WaterPanelState();
}

class _WaterPanelState extends ConsumerState<_WaterPanel> {
  bool _saving = false;

  Future<void> _log(int ml) async {
    if (_saving) return;
    setState(() => _saving = true);
    AscentHaptics.lightImpact();
    final dao = ref.read(waterDaoProvider);
    try {
      final id = await dao.addWater(ml);
      if (!mounted) return;
      AscentSnackBar.show(
        context,
        message: '$ml ml water logged',
        actionLabel: 'Undo',
        onAction: () => dao.deleteWater(id),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not log water.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ml = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final goal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2000;
    final now = DateTime.now();
    final behind = hydrationBehindMl(now: now, drankMl: ml, goalMl: goal);
    final perHour = waterMlPerHourNeeded(now: now, drankMl: ml, goalMl: goal);
    final remaining = waterRemainingMl(ml, goal);
    final expected = expectedWaterFraction(now);
    final progress = goal == 0 ? 0.0 : (ml / goal).clamp(0.0, 1.0);
    final met = goal > 0 && ml >= goal;
    return _Panel(
      id: 'water',
      color: t.water,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelTitle(
            glyph: AscentGlyph.water,
            color: t.water,
            title: 'Water',
            route: '/hydration',
            trailing: 'Goal ${litres(goal)} L',
          ),
          if (ml == 0)
            HomeEmpty(
              key: const ValueKey('home_water_empty'),
              glyph: AscentGlyph.water,
              color: t.water,
              title: 'Start with a glass',
              message: behind == null
                  ? 'Your goal is ${litres(goal)} L today.'
                  : 'Goal ${litres(goal)} L · ${_ml(behind)} behind pace',
              actions: [
                AscentSmallButton.filled(
                  key: const ValueKey('home_bento_water_add'),
                  label: '+250 ml',
                  semanticLabel: 'Log 250 ml of water',
                  color: t.water,
                  onPressed: _saving ? null : () => _log(250),
                ),
                AscentSmallButton(
                  key: const ValueKey('home_bento_water_add_500'),
                  label: '+500 ml',
                  semanticLabel: 'Log 500 ml of water',
                  onPressed: _saving ? null : () => _log(500),
                ),
              ],
            )
          else ...[
            const SizedBox(height: 10),
            // Bespoke living glass vessel + tabular readout + 1-tap pour.
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                LiquidVessel(
                  fill: progress,
                  width: 44,
                  height: 62,
                  compact: true,
                  goalMet: met,
                  paceFraction: expected,
                  semanticLabel: 'Tap glass to log 250 ml of water',
                  onTap: _saving ? null : () => _log(250),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Big(
                        value: litres(ml),
                        unit: ' / ${litres(goal)} L',
                        color: met ? t.success : t.water,
                      ),
                      const SizedBox(height: 2),
                      if (met)
                        _Line('Goal reached', color: t.success, bold: true)
                      else if (behind != null)
                        _Line(
                          '${_ml(behind)} behind pace',
                          color: t.warning,
                          bold: true,
                        )
                      else
                        _Line('On pace', color: t.success, bold: true),
                      if (!met && remaining > 0) ...[
                        const SizedBox(height: 1),
                        Text(
                          perHour != null
                              ? '${_ml(remaining)} left · ~$perHour ml/hr'
                              : '${_ml(remaining)} left today',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelTertiary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    AscentSmallButton.filled(
                      key: const ValueKey('home_bento_water_add'),
                      label: '+250',
                      semanticLabel: 'Log 250 ml of water',
                      color: met ? t.success : t.water,
                      onPressed: _saving ? null : () => _log(250),
                    ),
                    const SizedBox(height: 6),
                    AscentSmallButton(
                      key: const ValueKey('home_bento_water_add_500'),
                      label: '+500',
                      semanticLabel: 'Log 500 ml of water',
                      onPressed: _saving ? null : () => _log(500),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: '${(progress * 100).round()}% of today’s water',
              excludeSemantics: true,
              child: WaterPaceBar(
                progress: progress,
                expectedFraction: expected,
                goalMet: met,
                height: 8,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "1,300 ml" (thousands grouped).
String _ml(int ml) => '${NumberFormat.decimalPattern('en_IN').format(ml)} ml';

// Medicine ---------------------------------------------------------------------

class _MedicinePanel extends ConsumerWidget {
  const _MedicinePanel();

  Future<void> _take(
    BuildContext context,
    WidgetRef ref,
    MedicineLog dose,
    String name,
  ) async {
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    await service.toggleDose(dose.id, true);
    if (!context.mounted) return;
    AscentSnackBar.show(
      context,
      message: '$name taken',
      actionLabel: 'Undo',
      onAction: () => service.toggleDose(dose.id, false),
    );
  }

  Future<void> _takeAll(
    BuildContext context,
    WidgetRef ref,
    List<MedicineLog> due,
  ) async {
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    await service.setDoses([for (final d in due) d.id], true);
    if (!context.mounted) return;
    AscentSnackBar.show(
      context,
      message: '${due.length} doses taken',
      actionLabel: 'Undo',
      onAction: () => service.setDoses([for (final d in due) d.id], false),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final doses = <MedicineLog>[
      ...(ref.watch(todayMedicineLogsStreamProvider).value ?? const []),
    ]..sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
    final meds = <int, Medicine>{
      for (final m
          in ref.watch(activeMedicinesStreamProvider).value ??
              const <Medicine>[])
        m.id: m,
    };
    final plans = {
      for (final p in ref.watch(carePlansProvider).value ?? const <CarePlan>[])
        if (!p.isArchived) p.id: p,
    };
    final now = DateTime.now();
    // One line per moment (the user's call, Dec 2026), like the Medicine
    // screen: the time, what is due in a few words, and one tap for all.
    final moments = <String, List<MedicineLog>>{};
    for (final d in doses) {
      (moments[d.timeSlot] ??= []).add(d);
    }
    final done = moments.values.where((l) => l.every((d) => d.isTaken)).length;
    const cap = 4;
    final shown = moments.entries.take(cap).toList();

    return _Panel(
      id: 'medicine',
      color: t.care,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelTitle(
            glyph: AscentGlyph.medicine,
            color: t.care,
            title: 'Care Plan',
            route: '/medicine',
            trailing: moments.isEmpty ? null : '$done/${moments.length}',
          ),
          if (moments.isNotEmpty) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 5,
                color: t.lineFaint,
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(context)
                        ? 0
                        : 420,
                  ),
                  curve: Curves.easeOutCubic,
                  widthFactor: (done / moments.length).clamp(0.0, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: done >= moments.length ? t.success : t.care,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          if (doses.isEmpty)
            HomeEmpty(
              key: const ValueKey('home_medicine_empty'),
              glyph: AscentGlyph.medicine,
              color: t.care,
              title: 'No doses today',
              message: 'Add a medicine and we’ll remind you on time.',
              actionLabel: 'Add medicine',
              onAction: () => context.open('/medicine'),
            )
          else ...[
            const SizedBox(height: 4),
            for (final (i, e) in shown.indexed)
              _MomentLine(
                key: ValueKey('home_medicine_moment_${e.key}'),
                slot: e.key,
                logs: e.value,
                now: now,
                first: i == 0,
                summary: momentSummary([
                  for (final l in e.value) ?meds[l.medicineId],
                ], (m) => plans[m.carePlanId]?.title),
                onTake: (due) => due.length == 1
                    ? _take(
                        context,
                        ref,
                        due.single,
                        meds[due.single.medicineId]?.name ?? 'Medicine',
                      )
                    : _takeAll(context, ref, due),
              ),
            if (moments.length > cap)
              Align(
                alignment: Alignment.centerLeft,
                child: AscentSmallButton.ghost(
                  key: const ValueKey('home_medicine_more'),
                  label: '${moments.length - cap} more',
                  onPressed: () => context.open('/medicine'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One medicine moment: "9:00 am  Heart · 3" with a tick once it is all
/// taken, a Take button while it is due, or a Later button that opens it.
class _MomentLine extends StatelessWidget {
  const _MomentLine({
    super.key,
    required this.slot,
    required this.logs,
    required this.now,
    required this.first,
    required this.summary,
    required this.onTake,
  });

  final String slot;
  final List<MedicineLog> logs;
  final DateTime now;
  final bool first;
  final String summary;
  final ValueChanged<List<MedicineLog>> onTake;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final due = dueDoses(logs, now);
    final allSkipped =
        logs.isNotEmpty && logs.every((l) => l.skipReason != null);
    final taken =
        logs.isNotEmpty && !allSkipped && logs.every((l) => l.isTaken);
    final late = logs.any((l) => doseState(l, now) == DoseState.late);
    final time = _slot(slot).toLowerCase();
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: t.lineFaint)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              time,
              maxLines: 1,
              style: AscentTextStyles.tabular(AscentTextStyles.meta).copyWith(
                color: late && due.isEmpty ? t.warning : t.labelSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.row.copyWith(
                color: taken || allSkipped ? t.labelTertiary : t.label,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (allSkipped)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Skipped',
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else if (taken)
            Semantics(
              label: 'Taken',
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Center(child: AscentTick(done: true)),
              ),
            )
          else if (due.isNotEmpty)
            AscentSmallButton.filled(
              key: ValueKey('home_medicine_take_$slot'),
              label: 'Take',
              semanticLabel:
                  'Take ${logs.length == 1 ? summary : '$summary, ${due.length} doses'}',
              onPressed: () => onTake(due),
            )
          else if (late)
            AscentSmallButton.ghost(
              key: ValueKey('home_medicine_missed_$slot'),
              label: 'Missed',
              semanticLabel: 'Missed: $summary at $time. Open in Care Plan',
              onPressed: () => context.open(
                '/medicine?logIds=${logs.map((l) => l.id).join(',')}&logId=${logs.first.id}',
              ),
            )
          else
            // Not due yet: still a button (Arun's call, 15 Dec 2026), which
            // opens this moment on the Medicine screen.
            AscentSmallButton.ghost(
              key: ValueKey('home_medicine_later_$slot'),
              label: 'Later',
              semanticLabel: 'Later: $summary at $time. Open in Care Plan',
              onPressed: () => context.open(
                '/medicine?logIds=${logs.map((l) => l.id).join(',')}&logId=${logs.first.id}',
              ),
            ),
        ],
      ),
    );
  }
}

// Focus ------------------------------------------------------------------------

class _FocusPanel extends ConsumerWidget {
  const _FocusPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final minutes = ref.watch(studyStreakProvider).todaySeconds ~/ 60;
    final sessions =
        (ref.watch(homeLifeSessionsProvider).value ?? const <TimeSession>[])
            .where((s) => s.durationSeconds >= 60)
            .length;
    const goal = 60;
    final progress = (minutes / goal).clamp(0.0, 1.0);
    final tint = homeFocusTint(context);
    final goalReached = minutes >= goal;
    return _Panel(
      id: 'focus',
      color: tint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelTitle(
            glyph: AscentGlyph.focus,
            color: tint,
            title: 'Focus',
            route: '/focus',
            trailing: 'Goal $goal min',
          ),
          const SizedBox(height: 10),
          // Precision chronograph layout: mini radial dial beside session KPI & CTA.
          Row(
            children: [
              SizedBox(
                width: 88,
                height: 88,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: progress),
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(context)
                        ? 0
                        : 650,
                  ),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, child) => CustomPaint(
                    painter: _RingPainter(
                      value: v,
                      color: goalReached ? t.success : tint,
                      track: t.lineFaint,
                    ),
                    child: child,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          minutes == 0
                              ? Text(
                                  '–',
                                  style: AscentTextStyles.bigNumber.copyWith(
                                    color: t.labelTertiary,
                                    fontSize: 26,
                                  ),
                                )
                              : AscentRollingNumber(
                                  value: minutes,
                                  style: AscentTextStyles.bigNumber.copyWith(
                                    color: goalReached ? t.success : tint,
                                    fontSize: 26,
                                  ),
                                ),
                          Text(
                            'min',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelTertiary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goalReached
                          ? 'Daily goal reached'
                          : minutes == 0
                          ? 'Ready to focus'
                          : '${goal - minutes} min to goal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(
                        color: goalReached ? t.success : t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    _Line(
                      sessions > 0
                          ? '$sessions ${sessions == 1 ? 'session' : 'sessions'} today'
                          : 'Pick a block & begin',
                      color: t.labelSecondary,
                    ),
                    const SizedBox(height: 10),
                    AscentSmallButton.filled(
                      key: const ValueKey('home_bento_focus_start'),
                      label: 'Start focus',
                      color: goalReached ? t.success : tint,
                      onPressed: () => context.open('/focus'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.track});
  final double value;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.5;
    final c = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - stroke - 3;
    final r = Rect.fromCircle(center: c, radius: radius);

    // Mini 24-tick chronograph dial ring.
    final tickR = radius + stroke * 0.5 + 3;
    for (var i = 0; i < 24; i++) {
      final isMajor = i % 6 == 0;
      final frac = i / 24;
      final angle = -math.pi / 2 + frac * math.pi * 2;
      final len = isMajor ? 4.0 : 2.0;
      final p1 = Offset(
        c.dx + (tickR - len) * math.cos(angle),
        c.dy + (tickR - len) * math.sin(angle),
      );
      final p2 = Offset(
        c.dx + tickR * math.cos(angle),
        c.dy + tickR * math.sin(angle),
      );
      final lit = value > 0 && frac <= value;
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = lit
              ? color.withValues(alpha: 0.72)
              : track.withValues(alpha: isMajor ? 1.0 : 0.65)
          ..strokeWidth = isMajor ? 1.4 : 1.0
          ..strokeCap = StrokeCap.round,
      );
    }

    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (value > 0) {
      final sweep = math.pi * 2 * value.clamp(0.0, 1.0);
      canvas.drawArc(r, -math.pi / 2, sweep, false, p..color = color);
      final tipAngle = -math.pi / 2 + sweep;
      final tip = Offset(
        c.dx + radius * math.cos(tipAngle),
        c.dy + radius * math.sin(tipAngle),
      );
      canvas.drawCircle(tip, stroke * 0.55, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color;
}

// Money ------------------------------------------------------------------------

class _MoneyPanel extends ConsumerWidget {
  const _MoneyPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final today = ref.watch(todaySpendingStreamProvider).value ?? 0;
    final month = ref.watch(currentMonthSpendingStreamProvider).value ?? 0;
    final budget = ref.watch(overallBudgetStreamProvider).value;
    final recent =
        ref.watch(recentTransactionsStreamProvider).value ??
        const <FinanceTransaction>[];
    final last = recent.where((x) => x.type == 'expense').firstOrNull;
    final leaving = ref.watch(leavingNowProvider);
    final now = DateTime.now();
    final limit = budget != null && budget.monthlyLimit > 0
        ? budget.monthlyLimit
        : null;
    final over = limit != null && month > limit;
    final safeDaily = limit != null && !over
        ? computeSafeToSpendPerDay(
            now: now,
            budgetLeftMinor: ((limit - month) * 100).round(),
          )
        : null;
    final monthMinor = (month * 100).round();
    final add = AscentSmallButton.filled(
      key: const ValueKey('home_bento_money_add'),
      label: 'Add',
      semanticLabel: 'Add expense',
      color: t.money,
      onPressed: () => AddTransactionSheet.show(context),
    );
    return _Panel(
      id: 'money',
      color: t.money,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelTitle(
            glyph: AscentGlyph.money,
            color: t.money,
            title: 'Money',
            route: '/money',
            trailing: limit == null ? null : 'Budget ${rupees(limit)}',
          ),
          const SizedBox(height: 8),
          // Private-banking rolling readout + safe-to-spend-per-day coaching.
          Row(
            children: [
              Expanded(
                child: month == 0
                    ? Column(
                        key: const ValueKey('home_money_empty'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nothing spent this month',
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          const SizedBox(height: 2),
                          _Line(
                            'Add a spend, or let Money read your bank '
                            'messages',
                            color: t.labelTertiary,
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                AnimatedRupeeCounter(
                                  amountMinor: monthMinor,
                                  style: AscentTextStyles.heroNumber.copyWith(
                                    color: over ? t.danger : t.label,
                                    fontSize: 30,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'this month',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          _Line(
                            today == 0
                                ? 'Nothing spent today'
                                : '${rupees(today)} today',
                            color: today == 0 ? t.labelTertiary : null,
                          ),
                          if (safeDaily != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              '${money(safeDaily.perDayMinor)}/day safe · ${safeDaily.daysLeft}d left',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.money,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ] else if (over) ...[
                            const SizedBox(height: 2),
                            Text(
                              '${rupees(month - limit)} over budget',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.danger,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(width: 8),
              add,
            ],
          ),
          if (limit != null) ...[
            const SizedBox(height: 12),
            Semantics(
              label: '${(month / limit * 100).round()}% of this month’s budget',
              excludeSemantics: true,
              child: MoneyBudgetPaceBar(
                spentRatio: month / limit,
                monthElapsedRatio: monthElapsedFraction(now),
                overBudget: over,
                height: 7,
              ),
            ),
          ],
          // What leaves next: a renewal, SIP, EMI or bill.
          if (leaving.isNotEmpty) ...[
            const SizedBox(height: 10),
            _LeavingLine(leaving: leaving),
          ],
          if (last != null) ...[
            const SizedBox(height: 10),
            Text(
              'Last: ${last.title} · ${rupees(last.amount)} · '
              '${_when(last.date)}',
              key: const ValueKey('home_money_last'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Leaving soon: Netflix ₹799 · Tomorrow", and the 30-day total when more
/// than one payment is coming. Opens Money.
class _LeavingLine extends StatelessWidget {
  const _LeavingLine({required this.leaving});
  final List<Leaving> leaving;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final first = leaving.first;
    final when = leavingWhen(first, DateTime.now());
    final soon =
        first.kind == LeaveKind.failed ||
        first.on.difference(DateTime.now()).inDays < 2;
    final total = leaving.fold<int>(0, (n, l) => n + (l.amountMinor ?? 0));
    final what = first.amountMinor == null
        ? first.name
        : '${first.name} ${money(first.amountMinor!)}';
    return Semantics(
      button: true,
      label: 'Leaving soon: $what, $when',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('home_money_leaving'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MoneySubscriptionsScreen()),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Leaving soon',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                    Text(
                      '$what · $when',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(
                        color: soon ? t.danger : t.label,
                      ),
                    ),
                  ],
                ),
              ),
              if (leaving.length > 1 && total > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '${money(total)} in 30 days',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "Today", "Yesterday" or "3 Dec".
String _when(DateTime d) {
  final now = DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final diff = DateTime(now.year, now.month, now.day).difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat('d MMM').format(d);
}

/// Compact **Ascent Nourish** card on Home: 1-tap Fruit / Juice / Nuts logs
/// plus the next open healthy habit (zero calorie guilt, Undo supported).
class _NourishPanel extends ConsumerStatefulWidget {
  const _NourishPanel();

  @override
  ConsumerState<_NourishPanel> createState() => _NourishPanelState();
}

class _NourishPanelState extends ConsumerState<_NourishPanel> {
  bool _saving = false;

  Future<void> _quickLog(NourishPreset p, {int? habitId}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      AscentHaptics.lightImpact();
      final dao = ref.read(nourishDaoProvider);
      final id = await dao.logEntry(
        habitId: habitId,
        title: p.title,
        category: p.category.name,
        note: p.servingNote,
        fluidMl: p.fluidMl,
        logToWater: p.fluidMl != null,
      );
      if (!mounted) return;
      final extra = p.fluidMl == null ? '' : ' (+${p.fluidMl} ml Water)';
      AscentSnackBar.show(
        context,
        message: '${p.title} logged$extra',
        actionLabel: 'Undo',
        onAction: () => dao.deleteLogWithUndo(id),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final habits =
        ref.watch(nourishHabitsProvider).value ?? const <NourishHabit>[];
    final logs =
        ref.watch(todayNourishLogsProvider).value ?? const <NourishLog>[];
    final now = DateTime.now();
    final scheduled = habits
        .where((h) => h.isActive && isHabitScheduledOn(h, now.weekday))
        .toList();
    final loggedIds = {
      for (final l in logs)
        if (l.habitId != null) l.habitId!,
    };
    final doneCount = logs.where((l) => l.status == 'done').length;
    final nextOpen = scheduled.where((h) => !loggedIds.contains(h.id)).toList();
    final trailing = scheduled.isEmpty
        ? (doneCount == 0 ? null : '$doneCount logged')
        : '${scheduled.where((h) => loggedIds.contains(h.id)).length}/${scheduled.length}';

    return _Panel(
      id: 'nourish',
      color: t.success,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelTitle(
            glyph: AscentGlyph.life,
            color: t.success,
            title: 'Nourish',
            route: '/nourish',
            trailing: trailing,
          ),
          const SizedBox(height: 8),
          if (nextOpen.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nextOpen.first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.row.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Up next · ${formatNourishSlot(nextOpen.first.timeSlot)}',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AscentSmallButton.filled(
                  key: const ValueKey('home_nourish_next_done'),
                  label: 'Had it',
                  color: t.success,
                  onPressed: _saving
                      ? null
                      : () => _quickLog(
                          NourishPreset(
                            title: nextOpen.first.title,
                            category: NourishCategory.from(
                              nextOpen.first.category,
                            ),
                            servingNote: nextOpen.first.servingNote,
                            fluidMl: nextOpen.first.fluidMl,
                          ),
                          habitId: nextOpen.first.id,
                        ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                doneCount > 0
                    ? '$doneCount healthy ${doneCount == 1 ? 'item' : 'items'} logged today — add more in one tap.'
                    : 'Log fruits, fresh juice, nuts or a healthy meal.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final p in nourishQuickLogs.take(3))
                AscentSmallButton(
                  key: ValueKey('home_nourish_quick_${p.title}'),
                  label: p.title,
                  onPressed: _saving ? null : () => _quickLog(p),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
