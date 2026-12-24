import 'dart:math' as math;

import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../calendar/your_days.dart';
import '../../buddy/buddy_pulse_card.dart';
import '../../medicine/medicine_today.dart';
import '../../travel/journey/trip_at_hand.dart';
import '../model/home_day_provider.dart';
import '../widgets/home_weather.dart';
import 'home_header_v7.dart';

enum _GlassTab { things, water, spent, care, travel }

/// Home Header v8 — Interactive Chromatic Liquid Glass Mini-Screen (24 Dec).
/// - Zero `6–12–18–24` time bar
/// - Zero overlapping floating `HomeLivePill`
/// - Zero duplicate `NEXT` vs `CARE` entries: each domain appears ONCE
/// - Ambient slow-breathing chromatic glass refraction (honors disableAnimations)
/// - Tapping any live stat tile smoothly swaps/expands its frosted mini-screen
class HomeGlassHeader extends ConsumerStatefulWidget {
  const HomeGlassHeader({super.key, this.fullBleed = true});
  final bool fullBleed;

  @override
  ConsumerState<HomeGlassHeader> createState() => _HomeGlassHeaderState();
}

class _HomeGlassHeaderState extends ConsumerState<HomeGlassHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _aurora = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  _GlassTab? _selected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _aurora.stop();
    } else if (!_aurora.isAnimating) {
      _aurora.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _aurora.dispose();
    super.dispose();
  }

  String _compactRupees(double v) {
    if (v <= 0) return '₹0';
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}k';
    return '₹${v.round()}';
  }

  String _compactLiters(int ml) {
    if (ml <= 0) return '0L';
    final l = ml / 1000;
    return l == l.roundToDouble()
        ? '${l.round()}L'
        : '${l.toStringAsFixed(1)}L';
  }

  Future<void> _addWater() async {
    AscentHaptics.lightImpact();
    final dao = ref.read(waterDaoProvider);
    final id = await dao.addWater(250);
    ref.invalidate(buddyPulseProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: 'Added 250 ml water',
      actionLabel: 'Undo',
      onAction: () => dao.deleteWater(id),
    );
  }

  Future<void> _takeDueDoses(List<MedicineLog> due) async {
    if (due.isEmpty) return;
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    final ids = [for (final l in due) l.id];
    await service.setDoses(ids, true);
    ref.invalidate(buddyPulseProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: ids.length == 1
          ? 'Dose marked taken'
          : '${ids.length} doses marked taken',
      actionLabel: 'Undo',
      onAction: () => service.setDoses(ids, false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = widget.fullBleed
        ? MediaQuery.paddingOf(context).top + 10
        : 14.0;
    final profile = ref.watch(userProfileStreamProvider).value;
    final name = (profile?.name ?? '').trim();
    final first = name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;
    final display = first.isEmpty
        ? 'Your day'
        : '${first[0].toUpperCase()}${first.substring(1)}';
    final period = ref.watch(homePeriodProvider);
    final greet = switch (period) {
      DayPeriod.morning => 'Good morning',
      DayPeriod.afternoon => 'Good afternoon',
      DayPeriod.evening => 'Good evening',
      DayPeriod.night => 'Good night',
    };

    final on = ref.watch(unlockedFeaturesProvider);
    final hasThings = on.contains(AscentFeature.things);
    final hasCare = on.contains(AscentFeature.care);
    final hasMoney = on.contains(AscentFeature.money);
    final hasTravel = on.contains(AscentFeature.travel);

    final activities =
        ref.watch(todayActivitiesProvider).value ?? const <TodayActivityItem>[];
    final nonDose = activities.where((a) => !a.isDose).toList();
    final thingsOpen = nonDose
        .where((a) => a.status != TodayActivityStatus.done)
        .toList();
    final thingsDone = nonDose.length - thingsOpen.length;

    final waterMl = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final waterGoal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2500;

    final spent = hasMoney
        ? (ref.watch(currentMonthSpendingStreamProvider).value ?? 0.0)
        : 0.0;

    final meds =
        ref.watch(allMedicinesStreamProvider).value ?? const <Medicine>[];
    final medById = {for (final m in meds) m.id: m};
    final medLogs =
        ref.watch(todayMedicineLogsStreamProvider).value ??
        const <MedicineLog>[];
    final activeLogs = medLogs
        .where((l) => medById.containsKey(l.medicineId))
        .toList();
    final medTaken = activeLogs.where((l) => l.isTaken).length;
    final medRemaining = activeLogs.where((l) => !l.isTaken).toList();
    final now = DateTime.now();
    final dueNow = dueDoses(medRemaining, now);

    final liveTrip = hasTravel ? ref.watch(liveTripProvider) : null;
    final aheadTrip = hasTravel && liveTrip == null
        ? ref.watch(tripAtHandProvider)
        : null;
    final activeTrip = liveTrip ?? aheadTrip;

    final tabs = <_GlassTab>[
      if (hasThings) _GlassTab.things,
      if (hasCare) _GlassTab.water,
      if (hasMoney) _GlassTab.spent,
      if (hasCare) _GlassTab.care,
      if (activeTrip != null) _GlassTab.travel,
    ];

    final defaultTab = hasCare && (dueNow.isNotEmpty || medRemaining.isNotEmpty)
        ? _GlassTab.care
        : (tabs.isNotEmpty ? tabs.first : _GlassTab.things);
    final current = _selected != null && tabs.contains(_selected)
        ? _selected!
        : defaultTab;

    final rimColor = appDark
        ? CalmBluePalette.glassHeaderRimDark
        : CalmBluePalette.glassHeaderRimLight;
    final baseColor = appDark
        ? CalmBluePalette.glassHeaderBaseDark
        : CalmBluePalette.glassHeaderBaseLight;

    return Container(
      key: const ValueKey('home_now_panel'),
      decoration: BoxDecoration(
        color: baseColor,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
        border: Border(bottom: BorderSide(color: rimColor, width: 1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: HomeAppBrightnessScope(
        dark: appDark,
        child: Stack(
          children: [
            // Living ambient chromatic glass aurora (subtle, eye-safe at night).
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _aurora,
                  builder: (_, _) => CustomPaint(
                    painter: _ChromaticGlassPainter(
                      t: _aurora.value,
                      dark: appDark,
                    ),
                  ),
                ),
              ),
            ),
            // Specular inner top/edge glass sheen.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(32),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        CalmBluePalette.glassHeaderInk.withValues(
                          alpha: appDark ? 0.04 : 0.08,
                        ),
                        Colors.transparent,
                        CalmBluePalette.glassHeaderInk.withValues(
                          alpha: appDark ? 0.01 : 0.03,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(18, topPad, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Row 1: Unobstructed Date + Weather | Theme + Avatar
                  _GlassTopBar(initial: first.isEmpty ? null : first[0]),
                  const SizedBox(height: 14),
                  // Row 2: Crisp single-line greeting (zero noise dumped beneath)
                  Semantics(
                    header: true,
                    child: Text(
                      '$greet, $display',
                      key: const ValueKey('home_headline'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.greeting.copyWith(
                        color: CalmBluePalette.glassHeaderInk,
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.7,
                        height: 1.12,
                      ),
                    ),
                  ),
                  if (tabs.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    // Row 3: Strictly unique interactive domain selector tiles.
                    Row(
                      children: [
                        for (final (i, tab) in tabs.indexed) ...[
                          if (i > 0) const SizedBox(width: 7),
                          Expanded(
                            child: _DomainTile(
                              key: ValueKey('home_glass_tab_${tab.name}'),
                              label: switch (tab) {
                                _GlassTab.things => 'THINGS',
                                _GlassTab.water => 'WATER',
                                _GlassTab.spent => 'SPENT',
                                _GlassTab.care => 'CARE',
                                _GlassTab.travel => 'TRIP',
                              },
                              value: switch (tab) {
                                _GlassTab.things =>
                                  nonDose.isEmpty
                                      ? '0'
                                      : '$thingsDone/${nonDose.length}',
                                _GlassTab.water => _compactLiters(waterMl),
                                _GlassTab.spent => _compactRupees(spent),
                                _GlassTab.care =>
                                  activeLogs.isEmpty
                                      ? '–'
                                      : (medRemaining.isEmpty
                                            ? 'Done'
                                            : '${medRemaining.length}'),
                                _GlassTab.travel =>
                                  activeTrip!.trip.name.length > 7
                                      ? '${activeTrip.trip.name.substring(0, 6)}…'
                                      : activeTrip.trip.name,
                              },
                              active: tab == current,
                              onTap: () {
                                AscentHaptics.selectionClick();
                                setState(() => _selected = tab);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 11),
                    // Row 4: Frosted mini-screen panel expanding smoothly in place.
                    AnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        decoration: BoxDecoration(
                          color: CalmBluePalette.glassHeaderPanelFill,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: rimColor.withValues(alpha: 0.7),
                            width: 1,
                          ),
                        ),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.08),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          ),
                          child: KeyedSubtree(
                            key: ValueKey('home_glass_panel_${current.name}'),
                            child: switch (current) {
                              _GlassTab.things => _ThingsMiniPanel(
                                done: thingsDone,
                                total: nonDose.length,
                                openItems: thingsOpen.take(2).toList(),
                                onOpen: () => context.open(AscentTabs.things),
                              ),
                              _GlassTab.water => _WaterMiniPanel(
                                ml: waterMl,
                                goalMl: waterGoal,
                                onAdd: _addWater,
                                onOpen: () => context.open('/hydration'),
                              ),
                              _GlassTab.spent => _SpentMiniPanel(
                                amount: spent,
                                onOpen: () => context.open('/money'),
                              ),
                              _GlassTab.care => _CareMiniPanel(
                                taken: medTaken,
                                total: activeLogs.length,
                                remaining: medRemaining,
                                dueNow: dueNow,
                                medById: medById,
                                now: now,
                                onTakeDue: () => _takeDueDoses(dueNow),
                                onOpen: () => context.open('/medicine'),
                              ),
                              _GlassTab.travel => _TravelMiniPanel(
                                tripName: activeTrip!.trip.name,
                                subtitle: liveTrip != null
                                    ? (liveTrip.dayLabel(now) ?? 'Live now')
                                    : 'Upcoming trip',
                                onOpen: () => context.open(
                                  '/travel/trip?id=${activeTrip.id}',
                                ),
                              ),
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassTopBar extends ConsumerWidget {
  const _GlassTopBar({this.initial});
  final String? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final dateStr = DateFormat('EEE d MMM').format(now);
    final current =
        ref.watch(homeWeatherProvider).value?['current']
            as Map<String, dynamic>?;
    final temp = current == null
        ? null
        : '${(current['temperature_2m'] as num).round()}°';
    final appDark = HomeAppBrightnessScope.of(context);

    return Row(
      children: [
        Flexible(
          child: InkWell(
            key: const ValueKey('home_date'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              AscentHaptics.selectionClick();
              showYourDays(context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileIdle,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: CalmBluePalette.glassHeaderRimDark,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.calendarToday,
                    size: 13,
                    color: CalmBluePalette.glassHeaderInkSoft,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      temp == null ? dateStr : '$dateStr · $temp',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: CalmBluePalette.glassHeaderInk,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (temp == null)
          InkWell(
            key: const ValueKey('home_weather'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              AscentHaptics.selectionClick();
              showWeatherForecastSheet(context);
            },
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileIdle,
                shape: BoxShape.circle,
                border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
              ),
              child: Icon(
                AppIcons.wbSunny,
                size: 15,
                color: CalmBluePalette.glassHeaderInkSoft,
              ),
            ),
          ),
        const Spacer(),
        InkWell(
          key: const ValueKey('home_theme_toggle'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            AscentHaptics.selectionClick();
            ref
                .read(themeModeProvider.notifier)
                .setThemeMode(appDark ? ThemeMode.light : ThemeMode.dark);
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CalmBluePalette.glassHeaderTileIdle,
              shape: BoxShape.circle,
              border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
            ),
            child: AscentIcon(
              appDark ? AscentGlyph.sun : AscentGlyph.moon,
              size: 16,
              color: CalmBluePalette.glassHeaderInkSoft,
            ),
          ),
        ),
        const SizedBox(width: 7),
        InkWell(
          key: const ValueKey('home_avatar'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            AscentHaptics.selectionClick();
            context.go(AscentTabs.you);
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CalmBluePalette.glassHeaderTileActive,
              shape: BoxShape.circle,
              border: Border.all(color: CalmBluePalette.glassHeaderRimLight),
            ),
            child: Text(
              initial?.toUpperCase() ?? 'A',
              style: AscentTextStyles.meta.copyWith(
                color: CalmBluePalette.glassHeaderInk,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DomainTile extends StatelessWidget {
  const _DomainTile({
    super.key,
    required this.label,
    required this.value,
    required this.active,
    required this.onTap,
  });
  final String label;
  final String value;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: active ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, v, child) => DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(
                CalmBluePalette.glassHeaderTileIdle,
                CalmBluePalette.glassHeaderTileActive,
                v,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Color.lerp(
                  CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.45),
                  CalmBluePalette.glassHeaderRimLight,
                  v,
                )!,
                width: 1.0,
              ),
            ),
            child: child,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.55,
                    color: active
                        ? CalmBluePalette.glassHeaderInkSoft
                        : CalmBluePalette.glassHeaderInkMuted,
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: active
                          ? CalmBluePalette.glassHeaderInk
                          : CalmBluePalette.glassHeaderInkSoft,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassActionPill extends StatelessWidget {
  const _GlassActionPill(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(999),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderTileActive,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: CalmBluePalette.glassHeaderRimLight),
      ),
      child: Text(
        label,
        style: AscentTextStyles.meta.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: CalmBluePalette.glassHeaderInk,
        ),
      ),
    ),
  );
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.eyebrow,
    this.badge,
    required this.actionLabel,
    required this.onAction,
  });
  final String eyebrow;
  final String? badge;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        eyebrow,
        style: AscentTextStyles.eyebrow.copyWith(
          color: CalmBluePalette.glassHeaderInkSoft,
          fontSize: 10.5,
          letterSpacing: 0.7,
        ),
      ),
      if (badge != null) ...[
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            badge!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: CalmBluePalette.glassHeaderInkMuted,
              fontSize: 11.5,
            ),
          ),
        ),
      ],
      const Spacer(),
      _GlassActionPill(actionLabel, onTap: onAction),
    ],
  );
}

class _ThingsMiniPanel extends StatelessWidget {
  const _ThingsMiniPanel({
    required this.done,
    required this.total,
    required this.openItems,
    required this.onOpen,
  });
  final int done;
  final int total;
  final List<TodayActivityItem> openItems;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PanelHeader(
        eyebrow: 'THINGS',
        badge: total == 0 ? 'Clear' : '$done of $total done',
        actionLabel: total == 0 ? '+ Add' : 'Open ›',
        onAction: onOpen,
      ),
      const SizedBox(height: 8),
      if (openItems.isEmpty)
        Text(
          total == 0
              ? 'Nothing planned yet today.'
              : 'All tasks finished for today.',
          style: AscentTextStyles.body.copyWith(
            color: CalmBluePalette.glassHeaderInk,
            fontSize: 14,
          ),
        )
      else
        for (final item in openItems)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Container(
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    color: CalmBluePalette.glassHeaderInkSoft,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.body.copyWith(
                      color: CalmBluePalette.glassHeaderInk,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
    ],
  );
}

class _WaterMiniPanel extends StatelessWidget {
  const _WaterMiniPanel({
    required this.ml,
    required this.goalMl,
    required this.onAdd,
    required this.onOpen,
  });
  final int ml;
  final int goalMl;
  final VoidCallback onAdd;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final pct = goalMl <= 0 ? 0.0 : (ml / goalMl).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelHeader(
          eyebrow: 'WATER',
          badge: '${(pct * 100).round()}% of goal',
          actionLabel: '+ 250 ml',
          onAction: onAdd,
        ),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onOpen,
          child: Row(
            children: [
              Text(
                '${(ml / 1000).toStringAsFixed(1)} L',
                style: AscentTextStyles.cardTitle.copyWith(
                  color: CalmBluePalette.glassHeaderInk,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'of ${(goalMl / 1000).toStringAsFixed(1)} L',
                style: AscentTextStyles.meta.copyWith(
                  color: CalmBluePalette.glassHeaderInkMuted,
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              Text(
                'Details ›',
                style: AscentTextStyles.meta.copyWith(
                  color: CalmBluePalette.glassHeaderInkSoft,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 5,
            backgroundColor: CalmBluePalette.glassHeaderTileActive,
            valueColor: const AlwaysStoppedAnimation(
              CalmBluePalette.glassHeaderInk,
            ),
          ),
        ),
      ],
    );
  }
}

class _SpentMiniPanel extends StatelessWidget {
  const _SpentMiniPanel({required this.amount, required this.onOpen});
  final double amount;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PanelHeader(
        eyebrow: 'SPENT',
        badge: 'This month',
        actionLabel: 'Open Money ›',
        onAction: onOpen,
      ),
      const SizedBox(height: 8),
      Text(
        '₹${NumberFormat('#,##,###').format(amount.round())}',
        style: AscentTextStyles.cardTitle.copyWith(
          color: CalmBluePalette.glassHeaderInk,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 2),
      Text(
        'Tap Open Money to review categories & alerts.',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AscentTextStyles.meta.copyWith(
          color: CalmBluePalette.glassHeaderInkMuted,
          fontSize: 12,
        ),
      ),
    ],
  );
}

class _CareMiniPanel extends StatelessWidget {
  const _CareMiniPanel({
    required this.taken,
    required this.total,
    required this.remaining,
    required this.dueNow,
    required this.medById,
    required this.now,
    required this.onTakeDue,
    required this.onOpen,
  });
  final int taken;
  final int total;
  final List<MedicineLog> remaining;
  final List<MedicineLog> dueNow;
  final Map<int, Medicine> medById;
  final DateTime now;
  final VoidCallback onTakeDue;
  final VoidCallback onOpen;

  String _formatClock(String slot) {
    final parts = slot.split(':');
    final dt = DateTime(
      2000,
      1,
      1,
      int.tryParse(parts.first) ?? 0,
      parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
    return DateFormat('h:mm a').format(dt).toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...remaining]
      ..sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
    final nextSlot = sorted.firstOrNull?.timeSlot;
    final slotDoses = nextSlot == null
        ? const <MedicineLog>[]
        : sorted.where((l) => l.timeSlot == nextSlot).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelHeader(
          eyebrow: 'MEDICINE',
          badge: total == 0 ? 'None today' : '$taken of $total taken',
          actionLabel: dueNow.isNotEmpty
              ? (dueNow.length > 1 ? 'Take ${dueNow.length}' : 'Take')
              : 'Open ›',
          onAction: dueNow.isNotEmpty ? onTakeDue : onOpen,
        ),
        const SizedBox(height: 8),
        if (nextSlot == null)
          Text(
            total == 0
                ? 'No doses scheduled today.'
                : 'All doses complete for today.',
            style: AscentTextStyles.body.copyWith(
              color: CalmBluePalette.glassHeaderInk,
              fontSize: 14,
            ),
          )
        else ...[
          Text(
            '${_formatClock(nextSlot)} · ${slotDoses.length} ${slotDoses.length == 1 ? 'item' : 'items'} · ${doseIn(nextSlot, now)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.cardTitle.copyWith(
              color: CalmBluePalette.glassHeaderInk,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            slotDoses
                .take(3)
                .map((l) {
                  final m = medById[l.medicineId];
                  return m == null ? 'Medicine' : '${m.name} (${m.dosage})';
                })
                .join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: CalmBluePalette.glassHeaderInkSoft,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

class _TravelMiniPanel extends StatelessWidget {
  const _TravelMiniPanel({
    required this.tripName,
    required this.subtitle,
    required this.onOpen,
  });
  final String tripName;
  final String subtitle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PanelHeader(
        eyebrow: 'TRAVEL',
        badge: subtitle,
        actionLabel: 'Open trip ›',
        onAction: onOpen,
      ),
      const SizedBox(height: 8),
      Text(
        tripName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AscentTextStyles.cardTitle.copyWith(
          color: CalmBluePalette.glassHeaderInk,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

/// Subtle, living chromatic liquid glass aurora drift inside the Home header.
class _ChromaticGlassPainter extends CustomPainter {
  const _ChromaticGlassPainter({required this.t, required this.dark});
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final shift = (t - 0.5) * 0.14;
    final alphaScale = dark ? 0.52 : 0.78;

    void orb(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha * alphaScale),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    orb(
      Offset(size.width * (0.18 + shift), size.height * 0.12),
      size.width * 0.72,
      CalmBluePalette.glassHeaderCobalt,
      0.72,
    );
    orb(
      Offset(
        size.width * (0.86 - shift * 0.8),
        size.height * (0.34 + math.sin(t * math.pi) * 0.08),
      ),
      size.width * 0.56,
      CalmBluePalette.glassHeaderTeal,
      0.56,
    );
    orb(
      Offset(size.width * (0.62 + shift * 0.5), size.height * 0.92),
      size.width * 0.58,
      CalmBluePalette.glassHeaderDusk,
      0.42,
    );
  }

  @override
  bool shouldRepaint(covariant _ChromaticGlassPainter old) =>
      old.t != t || old.dark != dark;
}
