import '../../../core/services/haptics.dart';
import 'home_empty.dart';
import '../../money/add_transaction_sheet.dart';
import '../../money/money_activity.dart' show money;
import '../../money/money_leaving.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/streak/study_streak_provider.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../hydration/hydration_pace.dart';
import '../../medicine/care_forms.dart' show carePlansProvider;
import '../../../core/medicine/medicine_moments.dart' show momentSummary;
import '../../../shared/widgets/ascent_tick.dart';
import '../../medicine/medicine_today.dart' show DoseState, doseState, dueDoses;
import '../model/life_rows.dart';
import 'home_airy.dart';
import 'home_region.dart';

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

/// Home v7 Life: every feature gets its own roomy panel, always open, with
/// its number large, a picture of the day (a glass that fills, a focus
/// ring, one line per medicine moment, spending by category) and its one-tap
/// action right there. Water and medicine take the full width; focus and money sit side by side when there is room.
class HomeLifeSection extends ConsumerStatefulWidget {
  const HomeLifeSection({super.key});

  @override
  ConsumerState<HomeLifeSection> createState() => _HomeLifeSectionState();
}

/// Life is two small labelled boxes (the user's call, Dec 2026), each with
/// a two-way toggle that swaps its card in place, so nothing runs off the
/// screen: **Life** (Water | Medicine, on Medicine while a dose is due)
/// and **Work & wallet** (Focus | Money).
class _HomeLifeSectionState extends ConsumerState<HomeLifeSection> {
  String? _body, _work;

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(unlockedFeaturesProvider);
    final care = on.contains(AscentFeature.care);
    final focus = on.contains(AscentFeature.focus);
    final money = on.contains(AscentFeature.money);
    if (!care && !focus && !money) return const SizedBox.shrink();

    // A dose due now opens Life on Medicine, until the person picks.
    final logs = ref.watch(todayMedicineLogsStreamProvider).value ?? const [];
    final dueNow = care && dueDoses(logs, DateTime.now()).isNotEmpty;
    final body = _body ?? (dueNow ? 'medicine' : 'water');
    final work = _work ?? (focus ? 'focus' : 'money');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (care)
          HomeGroup(
            key: const ValueKey('home_day_card'),
            glyph: AscentGlyph.life,
            title: 'Life',
            child: _Switched(
              picked: body,
              tabs: const [('water', 'Water'), ('medicine', 'Medicine')],
              onPick: (id) => setState(() => _body = id),
              child: body == 'medicine'
                  ? const _MedicinePanel()
                  : const _WaterPanel(),
            ),
          ),
        if (focus || money)
          HomeGroup(
            key: const ValueKey('home_work_card'),
            glyph: AscentGlyph.focus,
            title: 'Work & wallet',
            child: _Switched(
              picked: work,
              tabs: [
                if (focus) ('focus', 'Focus'),
                if (money) ('money', 'Money'),
              ],
              onPick: (id) => setState(() => _work = id),
              child: work == 'money' && money
                  ? const _MoneyPanel()
                  : const _FocusPanel(),
            ),
          ),
      ],
    );
  }
}

/// A box's toggle (when it holds two) and the picked card under it.
class _Switched extends StatelessWidget {
  const _Switched({
    required this.picked,
    required this.tabs,
    required this.onPick,
    required this.child,
  });
  final String picked;
  final List<(String, String)> tabs;
  final ValueChanged<String> onPick;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tabs.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HomeGroup.inset,
              0,
              HomeGroup.inset,
              12,
            ),
            child: AscentSegmentedControl<String>(
              segments: [
                for (final (id, name) in tabs)
                  AscentSegment(
                    key: ValueKey('home_life_tab_$id'),
                    value: id,
                    label: name,
                  ),
              ],
              selected: picked,
              onChanged: onPick,
            ),
          ),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, ?current],
          ),
          child: KeyedSubtree(key: ValueKey(picked), child: child),
        ),
      ],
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
    final behind = hydrationBehindMl(
      now: DateTime.now(),
      drankMl: ml,
      goalMl: goal,
    );
    final progress = goal == 0 ? 0.0 : (ml / goal).clamp(0.0, 1.0);
    final reduce = MediaQuery.disableAnimationsOf(context);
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
            const SizedBox(height: 8),
            // The amount and how you're doing on the left, one-tap logs on
            // the right, today's progress as one slim line underneath.
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Big(
                        value: litres(ml),
                        unit: ' / ${litres(goal)} L',
                        color: t.water,
                      ),
                      const SizedBox(height: 2),
                      if (ml >= goal && goal > 0)
                        _Line('Goal reached', color: t.success, bold: true)
                      else if (behind != null)
                        _Line(
                          '${_ml(behind)} behind pace',
                          color: t.warning,
                          bold: true,
                        )
                      else
                        _Line('On pace', color: t.success, bold: true),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    AscentSmallButton(
                      key: const ValueKey('home_bento_water_add_500'),
                      label: '+500',
                      semanticLabel: 'Log 500 ml of water',
                      onPressed: _saving ? null : () => _log(500),
                    ),
                    AscentSmallButton.filled(
                      key: const ValueKey('home_bento_water_add'),
                      label: '+250',
                      semanticLabel: 'Log 250 ml of water',
                      color: t.water,
                      onPressed: _saving ? null : () => _log(250),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: '${(progress * 100).round()}% of today’s water',
              excludeSemantics: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: progress),
                  duration: Duration(milliseconds: reduce ? 0 : 500),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 6,
                    color: t.water,
                    backgroundColor: t.lineFaint,
                  ),
                ),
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
            title: 'Medicine',
            route: '/medicine',
            trailing: moments.isEmpty ? null : '$done/${moments.length}',
          ),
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
    final taken = logs.every((l) => l.isTaken);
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
                color: late ? t.warning : t.labelSecondary,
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
                color: taken ? t.labelTertiary : t.label,
                decoration: taken ? TextDecoration.lineThrough : null,
                decorationColor: t.labelTertiary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (taken)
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
              color: late ? t.warning : null,
              onPressed: () => onTake(due),
            )
          else
            // Not due yet: still a button (Arun's call, 15 Dec 2026), which
            // opens this moment on the Medicine screen.
            AscentSmallButton.ghost(
              key: ValueKey('home_medicine_later_$slot'),
              label: 'Later',
              semanticLabel: 'Later: $summary at $time. Open in Medicine',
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
    return _Panel(
      id: 'focus',
      color: homeFocusTint(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelTitle(
            glyph: AscentGlyph.focus,
            color: homeFocusTint(context),
            title: 'Focus',
            route: '/focus',
          ),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 104,
              height: 104,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: progress),
                duration: Duration(
                  milliseconds: MediaQuery.disableAnimationsOf(context)
                      ? 0
                      : 700,
                ),
                curve: Curves.easeOutCubic,
                builder: (context, v, child) => CustomPaint(
                  painter: _RingPainter(
                    value: v,
                    color: homeFocusTint(context),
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
                        Text(
                          minutes == 0 ? '–' : '$minutes',
                          style: AscentTextStyles.bigNumber.copyWith(
                            color: minutes == 0
                                ? t.labelTertiary
                                : homeFocusTint(context),
                            fontSize: 30,
                          ),
                        ),
                        Text(
                          'of $goal min',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelTertiary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (sessions > 0)
            _Line('$sessions ${sessions == 1 ? 'session' : 'sessions'} today'),
          // Side by side, actions line up at the bottom of both panels.
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: AscentSmallButton.filled(
              key: const ValueKey('home_bento_focus_start'),
              label: 'Start focus',
              onPressed: () => context.open('/focus'),
            ),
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
    const stroke = 9.0;
    final r = (Offset.zero & size).deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (value > 0) {
      canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        p..color = color,
      );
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
    final limit = budget != null && budget.monthlyLimit > 0
        ? budget.monthlyLimit
        : null;
    final over = limit != null && month > limit;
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
          // The month at a glance on the left, one tap to log on the right;
          // nothing big and empty when today has no spends.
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
                          _Big(
                            value: rupees(month),
                            unit: ' this month',
                            color: over ? t.danger : t.label,
                          ),
                          const SizedBox(height: 2),
                          _Line(
                            today == 0
                                ? 'Nothing spent today'
                                : '${rupees(today)} today',
                            color: today == 0 ? t.labelTertiary : null,
                          ),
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
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: (month / limit).clamp(0.0, 1.0),
                  minHeight: 6,
                  color: over ? t.danger : t.money,
                  backgroundColor: t.lineFaint,
                ),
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
        onTap: () => context.open('/money'),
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
