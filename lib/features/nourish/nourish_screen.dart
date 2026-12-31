import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/actions/open_apps.dart';
import '../../core/actions/quick_apps.dart';
import '../../core/notifications/nourish_alerts.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'nourish_forms.dart';
import 'nourish_memory.dart';
import 'nourish_models.dart';
import 'nourish_providers.dart';

/// **Ascent Nourish** — calm daily fuel suite for fruits, fresh juice, soaked
/// nuts, healthy meals, and herbal drinks (strictly separate from medical items
/// in **Ascent Care**). Zero calorie guilt; full upfront CRUD everywhere.
class NourishScreen extends ConsumerStatefulWidget {
  const NourishScreen({super.key});

  @override
  ConsumerState<NourishScreen> createState() => _NourishScreenState();
}

class _NourishScreenState extends ConsumerState<NourishScreen> {
  int _tab = 0; // 0 = Today, 1 = Habits, 2 = Insights
  final _quickCtrl = TextEditingController();
  NourishCategory? _catFilter;

  @override
  void dispose() {
    _quickCtrl.dispose();
    super.dispose();
  }

  Future<void> _logPreset(NourishPreset p, {int? habitId}) async {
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
    final fluidNote = p.fluidMl == null ? '' : ' (+${p.fluidMl} ml to Water)';
    showUndoSnackbar(
      context,
      message: '${p.title} logged$fluidNote',
      onUndo: () async {
        await dao.deleteLogWithUndo(id);
      },
    );
  }

  Future<void> _logHabit(NourishHabit h, {required bool skip}) async {
    AscentHaptics.lightImpact();
    final dao = ref.read(nourishDaoProvider);
    final id = await dao.logEntry(
      habitId: h.id,
      title: h.title,
      category: h.category,
      status: skip ? 'skipped' : 'done',
      note: h.servingNote,
      fluidMl: skip ? null : h.fluidMl,
      logToWater: !skip && h.fluidMl != null,
    );
    NourishAlerts.syncSoon(ref.read(databaseProvider));
    if (!mounted) return;
    final extra = (!skip && h.fluidMl != null)
        ? ' (+${h.fluidMl} ml Water)'
        : '';
    showUndoSnackbar(
      context,
      message: skip ? '${h.title} skipped' : '${h.title} done$extra',
      onUndo: () async {
        await dao.deleteLogWithUndo(id);
        NourishAlerts.syncSoon(ref.read(databaseProvider));
      },
    );
  }

  Future<void> _quickAdd() async {
    final text = _quickCtrl.text.trim();
    if (text.isEmpty) return;
    final remembered = await NourishItemMemory.lookup(text);
    final lower = text.toLowerCase();
    final category =
        remembered?.category ??
        (lower.contains('juice') || lower.contains('shake')
            ? NourishCategory.juice
            : lower.contains('tea') ||
                  lower.contains('water') ||
                  lower.contains('chaas') ||
                  lower.contains('coconut')
            ? NourishCategory.drink
            : lower.contains('almond') ||
                  lower.contains('nut') ||
                  lower.contains('seed') ||
                  lower.contains('walnut')
            ? NourishCategory.nuts
            : lower.contains('salad') || lower.contains('greens')
            ? NourishCategory.greens
            : lower.contains('dal') ||
                  lower.contains('roti') ||
                  lower.contains('lunch') ||
                  lower.contains('dinner') ||
                  lower.contains('breakfast') ||
                  lower.contains('egg') ||
                  lower.contains('oats')
            ? NourishCategory.meal
            : NourishCategory.fruit);
    final ml = remembered != null
        ? remembered.fluidMl
        : category.defaultFluidMl;

    final dao = ref.read(nourishDaoProvider);
    final id = await dao.logEntry(
      title: text,
      category: category.name,
      fluidMl: ml,
      logToWater: ml != null,
    );
    unawaited(
      NourishItemMemory.remember(title: text, category: category, fluidMl: ml),
    );
    _quickCtrl.clear();
    AscentHaptics.lightImpact();
    if (!mounted) return;
    final extra = ml == null ? '' : ' (+$ml ml Water)';
    showUndoSnackbar(
      context,
      message: '$text logged$extra',
      onUndo: () => dao.deleteLogWithUndo(id),
    );
  }

  Future<void> _logAgain(NourishLog prev) async {
    AscentHaptics.lightImpact();
    final dao = ref.read(nourishDaoProvider);
    final id = await dao.logEntry(
      habitId: prev.habitId,
      title: prev.title,
      category: prev.category,
      note: prev.note,
      fluidMl: prev.fluidMl,
      logToWater: prev.fluidMl != null,
    );
    NourishAlerts.syncSoon(ref.read(databaseProvider));
    if (!mounted) return;
    final extra = prev.fluidMl == null ? '' : ' (+${prev.fluidMl} ml Water)';
    showUndoSnackbar(
      context,
      message: '${prev.title} logged again$extra',
      onUndo: () => dao.deleteLogWithUndo(id),
    );
  }

  String _groceryListText(List<NourishHabit> habits) {
    final names = habits.isEmpty
        ? const [
            'Seasonal fruits',
            'Fresh juice ingredients',
            'Almonds & walnuts',
            'Salad greens',
          ]
        : habits
              .where((h) => h.isActive)
              .map((h) => h.title)
              .toSet()
              .take(8)
              .toList();
    return names.join(', ');
  }

  Future<void> _pushGroceryList(List<NourishHabit> habits) async {
    final names = habits.isEmpty
        ? [
            'Seasonal fruits',
            'Fresh juice ingredients',
            'Almonds & walnuts',
            'Salad greens',
          ]
        : habits
              .where((h) => h.isActive)
              .map((h) => h.title)
              .toSet()
              .take(8)
              .toList();
    final taskDao = ref.read(taskDaoProvider);
    final id = await taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Buy fresh fruits & nourishment',
        notes: Value('Ascent Nourish\n${names.map((n) => '• $n').join('\n')}'),
        plannedDate: Value(DateTime.now()),
      ),
    );
    AscentHaptics.lightImpact();
    if (!mounted) return;
    showUndoSnackbar(
      context,
      message: 'Grocery list added to Things',
      onUndo: () => taskDao.deleteTask(id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final habitsAsync = ref.watch(nourishHabitsProvider);
    final todayLogsAsync = ref.watch(todayNourishLogsProvider);
    final waterMl = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final waterGoal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2500;
    final rawName =
        ref.watch(userProfileStreamProvider).value?.name.trim() ?? '';
    final firstName = rawName.isEmpty
        ? null
        : rawName.split(RegExp(r'\s+')).first;

    return AscentScaffold(
      backdrop: BackdropTone.calm,
      title: 'Nourish',
      subtitle: 'Ascent Nourish · fruits, juice, water & daily fuel',
      showFeatureHelp: false,
      actions: [
        IconButton(
          tooltip: 'Water',
          icon: const Icon(AppIcons.waterDrop),
          onPressed: () => context.push('/hydration'),
        ),
        IconButton(
          key: const ValueKey('nourish_add_habit_btn'),
          tooltip: 'New habit',
          icon: const Icon(AppIcons.add),
          onPressed: () => showNourishHabitForm(context),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s10,
              AppSpace.s16,
              0,
            ),
            child: AscentSegmentedControl<int>(
              selected: _tab,
              accented: true,
              segments: const [
                AscentSegment(
                  value: 0,
                  label: 'Today',
                  key: ValueKey('nourish_tab_today'),
                ),
                AscentSegment(
                  value: 1,
                  label: 'Habits',
                  key: ValueKey('nourish_tab_habits'),
                ),
                AscentSegment(
                  value: 2,
                  label: 'Insights',
                  key: ValueKey('nourish_tab_insights'),
                ),
              ],
              onChanged: (next) => setState(() => _tab = next),
            ),
          ),
          Expanded(
            child: habitsAsync.when(
              loading: () => const ListSkeleton(),
              error: (_, _) => Center(
                child: AscentButton.ghost(
                  label: 'Couldn’t load Nourish. Try again',
                  onPressed: () => ref.invalidate(nourishHabitsProvider),
                ),
              ),
              data: (habits) {
                final todayLogs = todayLogsAsync.value ?? const <NourishLog>[];
                return switch (_tab) {
                  0 => _buildToday(
                    habits: habits,
                    todayLogs: todayLogs,
                    waterMl: waterMl,
                    waterGoal: waterGoal,
                    firstName: firstName,
                  ),
                  1 => _buildHabits(habits),
                  _ => _buildInsights(habits),
                };
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToday({
    required List<NourishHabit> habits,
    required List<NourishLog> todayLogs,
    required int waterMl,
    required int waterGoal,
    required String? firstName,
  }) {
    final t = context.tokens;
    final now = DateTime.now();
    final scheduledToday = habits
        .where((h) => h.isActive && isHabitScheduledOn(h, now.weekday))
        .toList();
    final logByHabit = <int, NourishLog>{
      for (final l in todayLogs)
        if (l.habitId != null) l.habitId!: l,
    };

    final openNow = <NourishHabit>[];
    final missed = <NourishHabit>[];
    final completedHabits = <(NourishHabit, NourishLog)>[];

    for (final h in scheduledToday) {
      if (_catFilter != null &&
          NourishCategory.from(h.category) != _catFilter) {
        continue;
      }
      final done = logByHabit[h.id];
      if (done != null) {
        completedHabits.add((h, done));
      } else {
        final at = habitTimeToday(h.timeSlot, now);
        if (now.isAfter(at.add(const Duration(minutes: 45)))) {
          missed.add(h);
        } else {
          openNow.add(h);
        }
      }
    }

    final oneOffLogs = todayLogs
        .where(
          (l) =>
              l.habitId == null &&
              (_catFilter == null ||
                  NourishCategory.from(l.category) == _catFilter),
        )
        .toList();
    final doneCount = scheduledToday
        .where((h) => logByHabit[h.id]?.status == 'done')
        .length;
    final totalHabits = scheduledToday.length;
    final allDone = totalHabits > 0 && openNow.isEmpty && missed.isEmpty;
    final pct = totalHabits == 0
        ? (todayLogs.isEmpty ? 0.0 : 1.0)
        : (doneCount / totalHabits).clamp(0.0, 1.0);

    return ListView(
      key: const ValueKey('nourish_today_list'),
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        AppSpace.s32,
      ),
      children: [
        // ── Personal Hero Card ──────────────────────────────────────────────
        AscentCard.solid(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(AppIcons.eco, size: 14, color: t.success),
                  const SizedBox(width: 6),
                  Text(
                    'ASCENT NOURISH',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.success,
                      letterSpacing: 1.0,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _NourishRing(
                    value: pct,
                    label: totalHabits == 0
                        ? '${todayLogs.length}'
                        : '${(pct * 100).round()}%',
                    sub: totalHabits == 0
                        ? 'logged'
                        : '$doneCount/$totalHabits',
                    color: allDone ? t.success : t.water,
                    track: t.recessed,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nourishGreeting(
                            now,
                            firstName: firstName,
                            allDone: allDone,
                            doneCount: doneCount,
                          ),
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: t.label,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          totalHabits == 0
                              ? 'Tap a fruit, juice or drink below — or add a daily habit.'
                              : allDone
                              ? 'Every healthy habit checked off today.'
                              : '${openNow.length + missed.length} left · zero guilt, just real fuel.',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: t.separator),
              const SizedBox(height: 10),
              // Live linked Water row inside Nourish suite.
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => context.push('/hydration'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(AppIcons.waterDrop, size: 16, color: t.water),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Water · ${(waterMl / 1000).toStringAsFixed(1)} / ${(waterGoal / 1000).toStringAsFixed(1)} L',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        'Open ›',
                        style: AscentTextStyles.caption.copyWith(
                          color: t.water,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── 1-Tap Quick Log Strip ───────────────────────────────────────────
        const SizedBox(height: AppSpace.s16),
        Text(
          'QUICK LOG',
          style: AscentTextStyles.eyebrow.copyWith(
            color: t.labelSecondary,
            letterSpacing: 0.85,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            spacing: 8,
            children: [
              for (final p in nourishQuickLogs)
                AppChip(
                  key: ValueKey('nourish_quick_${p.title}'),
                  label: p.fluidMl == null
                      ? p.title
                      : '${p.title} · +${p.fluidMl}',
                  icon: p.category.icon,
                  onTap: () => _logPreset(p),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: AppTextField(
                controller: _quickCtrl,
                hintText: 'Log anything (e.g. Pomegranate, 2 eggs)',
                onSubmitted: (_) => _quickAdd(),
              ),
            ),
            AscentButton.primary(
              key: const ValueKey('nourish_quick_add_btn'),
              label: 'Log',
              compact: true,
              onPressed: _quickAdd,
            ),
          ],
        ),

        // Optional category filter when habits exist.
        if (scheduledToday.length >= 4) ...[
          const SizedBox(height: AppSpace.s14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 7,
              children: [
                AppChip(
                  label: 'All',
                  isSelected: _catFilter == null,
                  onTap: () => setState(() => _catFilter = null),
                ),
                for (final c in NourishCategory.values)
                  AppChip(
                    label: c.label,
                    isSelected: _catFilter == c,
                    onTap: () =>
                        setState(() => _catFilter = _catFilter == c ? null : c),
                  ),
              ],
            ),
          ),
        ],

        // ── Open Now / Up Next ──────────────────────────────────────────────
        if (openNow.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s16),
          _NourishSection(
            title: 'Up next',
            count: openNow.length,
            tint: t.action,
          ),
          const SizedBox(height: 8),
          for (final h in openNow) ...[
            _TodayHabitCard(
              habit: h,
              missed: false,
              onHadIt: () => _logHabit(h, skip: false),
              onSkip: () => _logHabit(h, skip: true),
              onEdit: () => showNourishHabitForm(context, editing: h),
            ),
            const SizedBox(height: 8),
          ],
        ],

        // ── Missed Earlier (soft, forgiving) ────────────────────────────────
        if (missed.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s14),
          _NourishSection(
            title: 'Earlier today',
            count: missed.length,
            tint: t.warning,
          ),
          const SizedBox(height: 8),
          for (final h in missed) ...[
            _TodayHabitCard(
              habit: h,
              missed: true,
              onHadIt: () => _logHabit(h, skip: false),
              onSkip: () => _logHabit(h, skip: true),
              onEdit: () => showNourishHabitForm(context, editing: h),
            ),
            const SizedBox(height: 8),
          ],
        ],

        // ── Logged Today (upfront Edit / Delete on tap) ─────────────────────
        if (completedHabits.isNotEmpty || oneOffLogs.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s14),
          _NourishSection(
            title: 'Logged today',
            count: completedHabits.length + oneOffLogs.length,
            tint: t.success,
          ),
          const SizedBox(height: 8),
          for (final (_, log) in completedHabits) ...[
            _LoggedRowCard(
              log: log,
              onTap: () => showNourishLogForm(context, editing: log),
            ),
            const SizedBox(height: 8),
          ],
          for (final log in oneOffLogs) ...[
            _LoggedRowCard(
              log: log,
              onTap: () => showNourishLogForm(context, editing: log),
            ),
            const SizedBox(height: 8),
          ],
        ],

        if (habits.isEmpty && todayLogs.isEmpty) ...[
          const SizedBox(height: AppSpace.s16),
          EmptyState.inline(
            icon: AppIcons.eco,
            title: 'Build your daily healthy rhythm',
            actionLabel: 'Browse starter habits',
            onAction: () => setState(() => _tab = 1),
          ),
        ],
      ],
    );
  }

  Widget _buildHabits(List<NourishHabit> habits) {
    final t = context.tokens;
    final dao = ref.read(nourishDaoProvider);
    return ListView(
      key: const ValueKey('nourish_habits_list'),
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        AppSpace.s32,
      ),
      children: [
        AscentButton.primary(
          key: const ValueKey('nourish_create_habit'),
          label: 'Add healthy habit',
          icon: AppIcons.add,
          expanded: true,
          onPressed: () => showNourishHabitForm(context),
        ),
        const SizedBox(height: AppSpace.s16),
        if (habits.isNotEmpty) ...[
          _NourishSection(
            title: 'Your habits',
            count: habits.length,
            tint: t.labelSecondary,
          ),
          const SizedBox(height: 8),
          for (final h in habits) ...[
            () {
              final cat = NourishCategory.from(h.category);
              final tint = h.isActive ? cat.tint(t) : t.labelTertiary;
              return AscentCard.solid(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: tint.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(cat.icon, size: 18, color: tint),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                h.title,
                                style: AscentTextStyles.cardTitle.copyWith(
                                  color: h.isActive
                                      ? t.label
                                      : t.labelSecondary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                [
                                  formatNourishSlot(h.timeSlot),
                                  nourishDaysLabel(h.daysOfWeek),
                                  if (h.servingNote.isNotEmpty) h.servingNote,
                                  if (h.fluidMl != null)
                                    '+${h.fluidMl} ml Water',
                                ].join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.caption.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        AscentButton.tonal(
                          compact: true,
                          label: 'Edit',
                          icon: AppIcons.edit,
                          onPressed: () =>
                              showNourishHabitForm(context, editing: h),
                        ),
                        AscentButton.secondary(
                          compact: true,
                          label: h.isActive ? 'Pause' : 'Resume',
                          icon: h.isActive
                              ? AppIcons.pause
                              : AppIcons.playArrow,
                          onPressed: () async {
                            await dao.setHabitActive(h.id, !h.isActive);
                            NourishAlerts.syncSoon(ref.read(databaseProvider));
                          },
                        ),
                        AscentButton.destructive(
                          compact: true,
                          label: 'Delete',
                          icon: AppIcons.deleteOutline,
                          onPressed: () async {
                            final db = ref.read(databaseProvider);
                            final restore = await dao.deleteHabitWithUndo(h.id);
                            NourishAlerts.syncSoon(db);
                            if (!mounted) return;
                            showUndoSnackbar(
                              context,
                              message: '${h.title} deleted',
                              onUndo: () async {
                                await restore();
                                NourishAlerts.syncSoon(db);
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }(),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
        ],
        _NourishSection(
          title: 'Starter ideas (1 tap to add)',
          count: nourishTemplates.length,
          tint: t.success,
        ),
        const SizedBox(height: 8),
        for (final tpl in nourishTemplates) ...[
          AscentCard.solid(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tpl.category.tint(t).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    tpl.category.icon,
                    size: 17,
                    color: tpl.category.tint(t),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tpl.title,
                        style: AscentTextStyles.row.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        [
                          formatNourishSlot(tpl.timeSlot),
                          tpl.servingNote,
                          if (tpl.fluidMl != null) '+${tpl.fluidMl} ml Water',
                        ].where((s) => s.isNotEmpty).join(' · '),
                        style: AscentTextStyles.caption.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                AscentButton.tonal(
                  compact: true,
                  label: 'Add',
                  onPressed: () async {
                    await dao.saveHabit(
                      title: tpl.title,
                      category: tpl.category.name,
                      servingNote: tpl.servingNote,
                      timeSlot: tpl.timeSlot,
                      fluidMl: tpl.fluidMl,
                    );
                    NourishAlerts.syncSoon(ref.read(databaseProvider));
                    AscentHaptics.lightImpact();
                    if (mounted) {
                      AscentSnackBar.show(
                        context,
                        message: '${tpl.title} added to your daily plan',
                        icon: AppIcons.checkCircle,
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildInsights(List<NourishHabit> habits) {
    final t = context.tokens;
    final logs =
        ref.watch(allNourishLogsProvider).value ?? const <NourishLog>[];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = [
      for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i)),
    ];
    final byDate = <String, List<NourishLog>>{};
    for (final l in logs) {
      (byDate[l.dateStr] ??= []).add(l);
    }

    return ListView(
      key: const ValueKey('nourish_insights_list'),
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        AppSpace.s32,
      ),
      children: [
        // 7-day rhythm strip.
        AscentCard.solid(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Last 7 days',
                style: AscentTextStyles.cardTitle.copyWith(
                  color: t.label,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final d in days)
                    Builder(
                      builder: (_) {
                        final key = DateFormat('yyyy-MM-dd').format(d);
                        final count = (byDate[key] ?? const [])
                            .where((l) => l.status == 'done')
                            .length;
                        final active = count > 0;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              DateFormat('E').format(d).characters.first,
                              style: AscentTextStyles.caption.copyWith(
                                color: t.labelTertiary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: active ? t.success : t.recessed,
                                shape: BoxShape.circle,
                                border: active
                                    ? null
                                    : Border.all(color: t.separator),
                              ),
                              alignment: Alignment.center,
                              child: active
                                  ? Text(
                                      '$count',
                                      style: AscentTextStyles.caption.copyWith(
                                        color: t.onAction,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              AscentButton.secondary(
                compact: true,
                label: 'Add fruits & juice list to Things',
                icon: AppIcons.checklist,
                expanded: true,
                onPressed: () => _pushGroceryList(habits),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Order list on',
                    style: AscentTextStyles.caption.copyWith(
                      color: t.labelSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final app in groceryQuickApps)
                    AppChip(
                      key: ValueKey('nourish_order_${app.name.toLowerCase()}'),
                      label: app.name,
                      icon: AppIcons.openInNew,
                      onTap: () => openQuickApp(
                        context,
                        ref.read(openAppsProvider),
                        app,
                        copyText: _groceryListText(habits),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s16),
        // Category balance (7 days).
        AscentCard.solid(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Category balance',
                style: AscentTextStyles.cardTitle.copyWith(
                  color: t.label,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              for (final c in NourishCategory.values) ...[
                Builder(
                  builder: (_) {
                    final weekDays = {
                      for (final d in days) DateFormat('yyyy-MM-dd').format(d),
                    };
                    final activeDays = {
                      for (final l in logs)
                        if (l.status == 'done' &&
                            l.category == c.name &&
                            weekDays.contains(l.dateStr))
                          l.dateStr,
                    }.length;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Icon(c.icon, size: 16, color: c.tint(t)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.label,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Text(
                            '$activeDays/7 days',
                            style: AscentTextStyles.tabular(
                              AscentTextStyles.caption.copyWith(
                                color: activeDays > 0
                                    ? c.tint(t)
                                    : t.labelTertiary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s16),
        _NourishSection(
          title: 'Recent history (tap to edit)',
          count: logs.length,
          tint: t.labelSecondary,
        ),
        const SizedBox(height: 8),
        if (logs.isEmpty)
          EmptyState.inline(
            icon: AppIcons.history,
            title: 'Nothing logged yet',
            actionLabel: 'Log something now',
            onAction: () => setState(() => _tab = 0),
          )
        else
          for (final log in logs.take(40)) ...[
            _LoggedRowCard(
              log: log,
              showDate: true,
              onTap: () => showNourishLogForm(context, editing: log),
              onAgain: () => _logAgain(log),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _NourishRing extends StatelessWidget {
  const _NourishRing({
    required this.value,
    required this.label,
    required this.sub,
    required this.color,
    required this.track,
  });
  final double value;
  final String label;
  final String sub;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: 68,
      height: 68,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: Duration(milliseconds: reduce ? 0 : 450),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => CustomPaint(
          painter: _NourishRingPainter(value: v, color: color, track: track),
          child: child,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AscentTextStyles.tabular(
                      AscentTextStyles.label.copyWith(
                        color: t.label,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    sub,
                    style: AscentTextStyles.caption.copyWith(
                      color: t.labelSecondary,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NourishRingPainter extends CustomPainter {
  const _NourishRingPainter({
    required this.value,
    required this.color,
    required this.track,
  });
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final inset = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      inset,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (value > 0) {
      canvas.drawArc(
        inset,
        -math.pi / 2,
        math.pi * 2 * value.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_NourishRingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

class _NourishSection extends StatelessWidget {
  const _NourishSection({
    required this.title,
    required this.count,
    required this.tint,
  });
  final String title;
  final int count;
  final Color tint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      children: [
        Flexible(
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.eyebrow.copyWith(
              color: tint,
              letterSpacing: 0.85,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: AscentTextStyles.caption.copyWith(
              color: tint,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _TodayHabitCard extends StatelessWidget {
  const _TodayHabitCard({
    required this.habit,
    required this.missed,
    required this.onHadIt,
    required this.onSkip,
    required this.onEdit,
  });
  final NourishHabit habit;
  final bool missed;
  final VoidCallback onHadIt;
  final VoidCallback onSkip;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cat = NourishCategory.from(habit.category);
    final tint = missed ? t.warning : cat.tint(t);
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: missed ? t.warning.withValues(alpha: 0.30) : t.separator,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Builder(
            builder: (context) {
              final large = MediaQuery.textScalerOf(context).scale(1) > 1.35;
              final headerRow = Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(cat.icon, size: 18, color: tint),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          habit.title,
                          maxLines: large ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.row.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          [
                            formatNourishSlot(habit.timeSlot),
                            if (habit.servingNote.isNotEmpty) habit.servingNote,
                            if (habit.fluidMl != null) '+${habit.fluidMl} ml',
                          ].join(' · '),
                          maxLines: large ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.caption.copyWith(
                            color: missed ? t.warning : t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!large) ...[
                    const SizedBox(width: 8),
                    AscentButton.tonal(
                      compact: true,
                      label: 'Had it',
                      onPressed: onHadIt,
                    ),
                    IconButton(
                      tooltip: 'Skip',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        AppIcons.skipNext,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                      onPressed: onSkip,
                    ),
                    IconButton(
                      tooltip: 'Edit',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      icon: Icon(
                        AppIcons.edit,
                        size: 16,
                        color: t.labelTertiary,
                      ),
                      onPressed: onEdit,
                    ),
                  ],
                ],
              );
              if (!large) return headerRow;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  headerRow,
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      AscentButton.tonal(
                        compact: true,
                        label: 'Had it',
                        onPressed: onHadIt,
                      ),
                      AscentButton.secondary(
                        compact: true,
                        label: 'Skip',
                        onPressed: onSkip,
                      ),
                      AscentButton.ghost(
                        compact: true,
                        label: 'Edit',
                        onPressed: onEdit,
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LoggedRowCard extends StatelessWidget {
  const _LoggedRowCard({
    required this.log,
    required this.onTap,
    this.onAgain,
    this.showDate = false,
  });
  final NourishLog log;
  final VoidCallback onTap;
  final VoidCallback? onAgain;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final skipped = log.status == 'skipped';
    final cat = NourishCategory.from(log.category);
    final when = showDate
        ? DateFormat('d MMM · h:mm a').format(log.loggedAt).toLowerCase()
        : DateFormat('h:mm a').format(log.loggedAt).toLowerCase();
    return AscentCard.solid(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              skipped
                  ? Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: t.recessed,
                        shape: BoxShape.circle,
                        border: Border.all(color: t.separator),
                      ),
                      child: Icon(
                        AppIcons.skipNext,
                        size: 13,
                        color: t.labelTertiary,
                      ),
                    )
                  : const AscentTick(done: true, size: 24),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      log.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.row.copyWith(
                        color: skipped ? t.labelSecondary : t.label,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      [
                        cat.label,
                        when,
                        if (log.fluidMl != null && !skipped)
                          '+${log.fluidMl} ml Water',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.caption.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onAgain != null)
                IconButton(
                  tooltip: 'Had again',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(AppIcons.repeat, size: 17, color: t.action),
                  onPressed: onAgain,
                ),
              Icon(AppIcons.edit, size: 16, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
