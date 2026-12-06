import 'home_empty.dart';
import '../../money/add_transaction_sheet.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/scroll_card.dart';
import '../../hydration/hydration_pace.dart';
import '../../medicine/care_forms.dart' show carePlansProvider;
import '../../medicine/medicine_today.dart' show dueDoses;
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
/// ring, dose dots per course, spending by category) and its one-tap
/// action right there. Water and medicine take the full width; focus and money sit side by side when there is room.
class HomeLifeSection extends ConsumerWidget {
  const HomeLifeSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(unlockedFeaturesProvider);
    final t = context.tokens;
    final care = on.contains(AscentFeature.care);
    final focus = on.contains(AscentFeature.focus);
    final money = on.contains(AscentFeature.money);
    if (!care && !focus && !money) return const SizedBox.shrink();

    // What needs a look, for the header.
    final track = <bool>[];
    if (care) {
      final ml = ref.watch(todayWaterMlStreamProvider).value ?? 0;
      final goal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2000;
      track.add(
        hydrationBehindMl(now: DateTime.now(), drankMl: ml, goalMl: goal) ==
            null,
      );
      final doses =
          ref.watch(todayMedicineLogsStreamProvider).value ?? const [];
      if (doses.isNotEmpty) {
        track.add(
          missedDoses([
                for (final d in doses) (d.timeSlot, d.isTaken),
              ], DateTime.now()) ==
              0,
        );
      }
    }

    return Column(
      key: const ValueKey('home_day_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: HomeRegionHeader(
            glyph: AscentGlyph.life,
            title: 'Life',
            tint: t.care,
            count: onTrackLabel(track),
          ),
        ),
        if (care) ...[const _WaterPanel(), const _MedicinePanel()],
        if (focus || money)
          _Pair(
            left: focus ? const _FocusPanel() : null,
            right: money ? const _MoneyPanel() : null,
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
    child: HomeRegion(
      margin: _Unpadded.of(context)
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: child,
    ),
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
              AppIcon3D(glyph: glyph, color: color, size: 32),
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

/// Focus and money side by side when there is room; stacked on narrow
/// screens or with large text.
class _Pair extends StatelessWidget {
  const _Pair({this.left, this.right});
  final Widget? left, right;

  @override
  Widget build(BuildContext context) {
    final items = [?left, ?right];
    if (items.length == 1) return items.single;
    return LayoutBuilder(
      builder: (context, box) {
        final roomy =
            box.maxWidth >= 360 &&
            MediaQuery.textScalerOf(context).scale(1) < 1.25;
        if (!roomy) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _Unpadded(child: items[0])),
                const SizedBox(width: 12),
                Expanded(child: _Unpadded(child: items[1])),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Tells a panel inside [_Pair] to drop its own outer margin.
class _Unpadded extends InheritedWidget {
  const _Unpadded({required super.child});
  static bool of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<_Unpadded>() != null;
  @override
  bool updateShouldNotify(_Unpadded old) => false;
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
    HapticFeedback.lightImpact();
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
    HapticFeedback.lightImpact();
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
    HapticFeedback.lightImpact();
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
    final taken = doses.where((d) => d.isTaken).length;
    final missed = missedDoses([
      for (final d in doses) (d.timeSlot, d.isTaken),
    ], now);
    final next = doses.where((d) => !d.isTaken).firstOrNull;
    final nextMed = next == null ? null : meds[next.medicineId];
    // Everything due at the next dose time is taken together: four pills
    // at 4 pm are one tap, not four.
    final slot = [
      for (final d in doses)
        if (next != null && !d.isTaken && d.timeSlot == next.timeSlot) d,
    ];
    final slotNames = [
      for (final d in slot) meds[d.medicineId]?.name ?? 'Medicine',
    ];
    final nextLate =
        next != null && missedDoses([(next.timeSlot, false)], now) > 0;
    final groups = _byCourse(doses, meds, plans);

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
            trailing: doses.isEmpty ? null : '$taken of ${doses.length} taken',
          ),
          if (doses.isEmpty) ...[
            HomeEmpty(
              key: const ValueKey('home_medicine_empty'),
              glyph: AscentGlyph.medicine,
              color: t.care,
              title: 'No doses today',
              message: 'Add a medicine and we’ll remind you on time.',
              actionLabel: 'Add medicine',
              onAction: () => context.open('/medicine'),
            ),
          ] else ...[
            const SizedBox(height: 8),
            if (next != null)
              // The next dose, called out with its action.
              Container(
                key: const ValueKey('home_life_next_dose'),
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                decoration: BoxDecoration(
                  color: t.care.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${nextLate ? 'DUE' : 'NEXT'} · '
                            '${_slot(next.timeSlot).toUpperCase()}',
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: nextLate ? t.danger : t.care,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            slot.length > 1
                                ? '${slot.length} medicines'
                                : nextMed?.name ?? 'Medicine',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.nowTitle.copyWith(
                              color: t.label,
                              fontSize: 18,
                            ),
                          ),
                          if (slot.length > 1 ||
                              (nextMed?.dosage.trim() ?? '').isNotEmpty)
                            Text(
                              slot.length > 1
                                  ? slotNames.join(', ')
                                  : nextMed!.dosage.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AscentSmallButton.filled(
                      key: const ValueKey('home_bento_medicine_take'),
                      label: slot.length > 1 ? 'Take all' : 'Take',
                      semanticLabel: slot.length > 1
                          ? 'Take all ${slot.length} medicines'
                          : 'Take ${nextMed?.name ?? 'medicine'}',
                      onPressed: () => slot.length > 1
                          ? _takeAll(context, ref, slot)
                          : _take(
                              context,
                              ref,
                              next,
                              nextMed?.name ?? 'Medicine',
                            ),
                    ),
                  ],
                ),
              )
            else
              _Line('All doses taken today', color: t.success, bold: true),
            if (missed > 0) ...[
              const SizedBox(height: 8),
              _Line(
                '$missed ${missed == 1 ? 'dose' : 'doses'} still to take',
                color: t.warning,
                bold: true,
              ),
            ],
            const SizedBox(height: 8),
            // One line per course: its dose dots and how far along it is.
            ScrollCard(
              key: const ValueKey('home_life_doses'),
              bare: true,
              divider: false,
              scrollAfter: 5,
              maxHeight: 5 * 46.0,
              fadeColor: HomeRegion.solid(context),
              itemCount: groups.length,
              itemBuilder: (context, i) {
                final (name, list) = groups[i];
                final done = list.where((d) => d.isTaken).length;
                final due = dueDoses(list, now);
                return _CourseLine(
                  key: ValueKey('home_course_$name'),
                  name: name,
                  onTakeAll: due.length > 1
                      ? () => _takeAll(context, ref, due)
                      : null,
                  states: [
                    for (final d in list)
                      d.isTaken
                          ? _DotState.done
                          : missedDoses([(d.timeSlot, false)], now) > 0
                          ? _DotState.missed
                          : _DotState.open,
                  ],
                  count: '$done/${list.length}',
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _CourseLine extends StatelessWidget {
  const _CourseLine({
    super.key,
    required this.name,
    required this.states,
    required this.count,
    this.onTakeAll,
  });
  final String name, count;
  final List<_DotState> states;

  /// Takes every due dose of this course in one tap (a whole pack).
  final VoidCallback? onTakeAll;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.lineFaint)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(flex: 4, child: _Dots(states: states)),
            const SizedBox(width: 8),
            Text(
              count,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            if (onTakeAll != null) ...[
              const SizedBox(width: 6),
              Flexible(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AscentSmallButton.filled(
                    key: ValueKey('home_course_take_all_$name'),
                    label: 'Take all',
                    onPressed: onTakeAll,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _DotState { done, missed, open }

/// As many dots as fit on one line, then "+N".
class _Dots extends StatelessWidget {
  const _Dots({required this.states});
  final List<_DotState> states;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return LayoutBuilder(
      builder: (context, box) {
        final fit = ((box.maxWidth - 30) / 14).floor().clamp(1, 24);
        final cap = states.length <= fit + 1 ? states.length : fit;
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            for (final s in states.take(cap)) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: switch (s) {
                    _DotState.done => t.success,
                    _DotState.missed => t.danger,
                    _DotState.open => Colors.transparent,
                  },
                  border: s == _DotState.open
                      ? Border.all(color: t.labelTertiary, width: 1.5)
                      : null,
                ),
              ),
              const SizedBox(width: 4),
            ],
            if (states.length > cap)
              Flexible(
                child: Text(
                  '+${states.length - cap}',
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelTertiary,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Doses grouped the way a prescription reads: each course ("Fever",
/// "Medicines for Mum") together, then anything on its own by part of the
/// day. Time order inside each group.
List<(String, List<MedicineLog>)> _byCourse(
  List<MedicineLog> doses,
  Map<int, Medicine> meds,
  Map<int, CarePlan> plans,
) {
  String part(String slot) {
    final h = int.tryParse(slot.split(':').first) ?? 0;
    return h < 12
        ? 'Morning'
        : h < 17
        ? 'Afternoon'
        : h < 21
        ? 'Evening'
        : 'Night';
  }

  final courses = <String, List<MedicineLog>>{};
  final loose = <String, List<MedicineLog>>{};
  for (final d in doses) {
    final plan = plans[meds[d.medicineId]?.carePlanId];
    if (plan != null) {
      (courses[plan.title] ??= []).add(d);
    } else {
      (loose[part(d.timeSlot)] ??= []).add(d);
    }
  }
  return [
    for (final e in courses.entries) (e.key, e.value),
    for (final e in loose.entries) (e.key, e.value),
  ];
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
          if (_Unpadded.of(context)) const Spacer(),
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
                          const _Line(
                            'Log a spend, or let Money read bank SMS',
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

/// "Today", "Yesterday" or "3 Dec".
String _when(DateTime d) {
  final now = DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final diff = DateTime(now.year, now.month, now.day).difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat('d MMM').format(d);
}
