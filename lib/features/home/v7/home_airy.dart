import '../../../core/services/haptics.dart';

import 'package:flutter/material.dart';
import 'home_dark_glass.dart';
import 'home_region.dart';
import '../../rituals/home_ritual_row.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../medicine/medicine_today.dart';
import '../../nourish/nourish_models.dart';
import '../../nourish/nourish_providers.dart';
import '../model/home_day_provider.dart';
import '../widgets/home_now_card.dart';
import 'home_header_v7.dart';

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// Mind's colour on Home: teal (the pillar token is indigo).
Color homeMindTint(BuildContext context) =>
    _dark(context) ? CalmBluePalette.darkTileMind : CalmBluePalette.tileMind;

/// Focus's colour on Home: amber, so it never matches Mind or Things.
Color homeFocusTint(BuildContext context) =>
    _dark(context) ? CalmBluePalette.darkTileFocus : CalmBluePalette.tileFocus;

/// A shortcut on Home's icon row.
class HomeAppShortcut {
  const HomeAppShortcut(this.id, this.label, this.icon, this.color, this.route);
  final String id, label, route;
  final IconData icon;
  final Color color;
}

/// The shortcuts for the features this person has on, in pillar order.
List<HomeAppShortcut> homeAppShortcuts(
  AscentTokens t,
  Set<AscentFeature> on, {
  bool dark = false,
}) => [
  if (on.contains(AscentFeature.things))
    HomeAppShortcut(
      'things',
      'Things',
      AppIcons.checklistFill,
      t.action,
      AscentTabs.things,
    ),
  if (on.contains(AscentFeature.care))
    HomeAppShortcut(
      'medicine',
      'Care Plan',
      AppIcons.medicationFill,
      t.care,
      '/medicine',
    ),
  if (on.contains(AscentFeature.nourish)) ...[
    HomeAppShortcut('nourish', 'Nourish', AppIcons.eco, t.success, '/nourish'),
    HomeAppShortcut(
      'water',
      'Water',
      AppIcons.waterDropFill,
      t.water,
      '/hydration',
    ),
  ],
  if (on.contains(AscentFeature.focus))
    HomeAppShortcut(
      'focus',
      'Focus',
      AppIcons.timerFill,
      dark ? CalmBluePalette.darkTileFocus : CalmBluePalette.tileFocus,
      '/focus',
    ),
  if (on.contains(AscentFeature.mind))
    HomeAppShortcut(
      'mind',
      'Mind',
      AppIcons.lightbulb,
      dark ? CalmBluePalette.darkTileMind : CalmBluePalette.tileMind,
      '/thought-wall',
    ),
  if (on.contains(AscentFeature.money))
    HomeAppShortcut('money', 'Money', AppIcons.walletFill, t.money, '/money'),
  if (on.contains(AscentFeature.travel))
    HomeAppShortcut(
      'travel',
      'Travel',
      AppIcons.luggageFill,
      t.warning,
      '/travel',
    ),
  if (on.contains(AscentFeature.vault))
    HomeAppShortcut(
      'vault',
      'Vault',
      AppIcons.lockFill,
      t.labelSecondary,
      '/vault',
    ),
];

/// A row of feature shortcut icons with live numeric count badges whenever
/// items need attention (23 Dec 2026). Every feature fits across.
class HomeAppRow extends ConsumerWidget {
  const HomeAppRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final on = ref.watch(unlockedFeaturesProvider);
    final items = homeAppShortcuts(
      t,
      on,
      dark: Theme.of(context).brightness == Brightness.dark,
    );
    if (items.isEmpty) return const SizedBox.shrink();

    final activities =
        ref.watch(todayActivitiesProvider).value ?? const <TodayActivityItem>[];
    final thingsCount = activities
        .where((a) => !a.isDose && a.status != TodayActivityStatus.done)
        .length;
    final meds =
        ref.watch(allMedicinesStreamProvider).value ?? const <Medicine>[];
    final activeMedIds = {
      for (final m in meds)
        if (m.isActive) m.id,
    };
    final medLogs =
        ref.watch(todayMedicineLogsStreamProvider).value ??
        const <MedicineLog>[];
    final now = DateTime.now();
    // Only badge active doses that are actively due right now (0–30 min window),
    // never paused/deleted/future/missed doses.
    final medCount = dueDoses(
      medLogs.where((l) => activeMedIds.contains(l.medicineId)).toList(),
      now,
    ).length;
    final waterMl = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final waterGoal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2000;
    final waterGlassesLeft = waterGoal > waterMl
        ? ((waterGoal - waterMl + 249) ~/ 250)
        : 0;
    final nourishHabits =
        ref.watch(nourishHabitsProvider).value ?? const <NourishHabit>[];
    final nourishLogs =
        ref.watch(todayNourishLogsProvider).value ?? const <NourishLog>[];
    final loggedHabitIds = {
      for (final l in nourishLogs)
        if (l.habitId != null) l.habitId!,
    };
    final nourishLeft = nourishHabits
        .where(
          (h) =>
              h.isActive &&
              isHabitScheduledOn(h, now.weekday) &&
              !loggedHabitIds.contains(h.id),
        )
        .length;
    final recentThoughts =
        ref.watch(_homeShortcutThoughtsProvider).value ?? const <Thought>[];
    final today = DateTime(now.year, now.month, now.day);
    final mindCount = recentThoughts
        .where(
          (th) =>
              !th.isArchived &&
              !th.isCompleted &&
              !th.createdAt.isBefore(today),
        )
        .length;
    final hasTrip =
        ref.watch(liveTripProvider) != null ||
        ref.watch(tripAtHandProvider) != null;

    int? countFor(String id) {
      final n = switch (id) {
        'things' => thingsCount,
        'medicine' => medCount,
        'nourish' => nourishLeft,
        'water' => waterGlassesLeft,
        'mind' => mindCount,
        'travel' => hasTrip ? 1 : 0,
        _ => 0,
      };
      return n > 0 ? n : null;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dockRow = LayoutBuilder(
      builder: (context, box) {
        final minSlot = items.length > 7 ? 44.0 : 0.0;
        final fits = box.maxWidth / items.length >= minSlot;
        final width = fits ? box.maxWidth / items.length : 46.0;
        final row = Row(
          children: [
            for (final s in items)
              SizedBox(
                width: width,
                child: _AppIcon(shortcut: s, count: countFor(s.id)),
              ),
          ],
        );
        if (fits) return row;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: row,
        );
      },
    );

    if (isDark) {
      return HomeDarkGlassCard(
        key: const ValueKey('home_apps'),
        radius: 20,
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
        child: dockRow,
      );
    }

    return Container(
      key: const ValueKey('home_apps'),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.label.withValues(alpha: .14)),
      ),
      child: dockRow,
    );
  }
}

final _homeShortcutThoughtsProvider = StreamProvider.autoDispose<List<Thought>>(
  (ref) => ref.watch(thoughtDaoProvider).watchRecentThoughts(limit: 20),
);

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.shortcut, this.count});
  final HomeAppShortcut shortcut;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final badgeText = count == null ? null : (count! > 9 ? '9+' : '$count');
    final semanticsLabel = count == null
        ? shortcut.label
        : '${shortcut.label}, $count';
    return Tooltip(
      message: semanticsLabel,
      child: Semantics(
        button: true,
        label: semanticsLabel,
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('home_app_${shortcut.id}'),
          radius: 24,
          onTap: () {
            AscentHaptics.selectionClick();
            context.open(shortcut.route);
          },
          child: SizedBox(
            height: 44,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(shortcut.icon, size: 22, color: shortcut.color),
                  if (badgeText != null)
                    Positioned(
                      key: ValueKey('home_app_badge_${shortcut.id}'),
                      top: -6,
                      right: -9,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: dark ? t.raised : t.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: shortcut.color.withValues(
                              alpha: dark ? .85 : .55,
                            ),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          badgeText,
                          style: AscentTextStyles.meta.copyWith(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: t.label,
                            height: 1.0,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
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

/// Full-width obsidian slate Home header (23 Dec 2026): extends edge-to-edge
/// behind the status bar with rounded bottom corners, holding the greeting,
/// Now focus, compact contextual trip/summary row, rituals, and the three
/// headline numbers on a scoped dark theme so text and bordered buttons stay
/// razor-sharp in both light and dark app modes.
class HomeNowPanel extends StatelessWidget {
  const HomeNowPanel({super.key, this.header, this.fullBleed = true});

  /// The date row and hello, drawn at the top of the header.
  final Widget? header;

  /// Paints edge-to-edge behind the status bar when true (default on Home).
  final bool fullBleed;

  @override
  Widget build(BuildContext context) {
    final appDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = fullBleed ? MediaQuery.paddingOf(context).top + 10 : 14.0;
    return Container(
      key: const ValueKey('home_now_panel'),
      decoration: homeHeaderSurfaceDecoration(context),
      clipBehavior: Clip.antiAlias,
      child: HomeAppBrightnessScope(
        dark: appDark,
        child: Theme(
          data: AscentTheme.dark(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, topPad, 18, 12),
            child: Builder(builder: _body),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header case final header?) ...[
          header,
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: t.separator),
          const SizedBox(height: 14),
        ],
        const HomeNowCard(bare: true),
        const _HeaderTravelSummary(),
        const HomeRitualRow(),
        const SizedBox(height: 12),
        Divider(height: 1, thickness: 1, color: t.separator),
        const SizedBox(height: 6),
        const HomeRingCards(),
      ],
    );
  }
}

/// Compact 1-line Travel summary inside the obsidian header whenever a trip is
/// active or upcoming — tapping jumps straight into the trip.
class _HeaderTravelSummary extends ConsumerWidget {
  const _HeaderTravelSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.travel)) {
      return const SizedBox.shrink();
    }
    final live = ref.watch(liveTripProvider);
    final upcoming = live == null ? ref.watch(tripAtHandProvider) : null;
    final trip = live ?? upcoming;
    if (trip == null) return const SizedBox.shrink();
    final t = context.tokens;
    final now = DateTime.now();
    final label = live != null
        ? [live.trip.name, ?live.dayLabel(now)].join(' · ')
        : '${trip.trip.name} · Upcoming';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InkWell(
        key: const ValueKey('home_header_travel_summary'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.open('/travel/trip?id=${trip.id}'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: t.label.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.separator),
          ),
          child: Row(
            children: [
              Icon(AppIcons.luggage, size: 15, color: t.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(AppIcons.chevronRight, size: 15, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Three small cards with a ring each: things done, water, focus. Each
/// opens its feature.
class HomeRingCards extends ConsumerWidget {
  const HomeRingCards({super.key});

  static const _routes = [AscentTabs.things, '/hydration', '/focus'];

  /// "₹8.6k", "₹950", "–".
  static String _compact(double rupees) {
    if (rupees <= 0) return '–';
    if (rupees >= 100000) return '₹${(rupees / 100000).toStringAsFixed(1)}L';
    if (rupees >= 1000) return '₹${(rupees / 1000).toStringAsFixed(1)}k';
    return '₹${rupees.round()}';
  }

  static const _glyphs = [
    AscentGlyph.things,
    AscentGlyph.water,
    AscentGlyph.focus,
  ];

  /// What to do first, shown in place of "–" while a ring is empty.
  static const _starts = ['Add a thing', 'Log water', 'Start focus'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final lines = ref.watch(homeSummaryProvider.select((s) => s.lines));
    final colors = [t.action, t.water, t.focus];
    final narrow = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    Widget card(int i, SummaryLine l, {double? progress, String? badge}) =>
        _RingCard(
          key: ValueKey('home_ring_$i'),
          label: l.label,
          notes: l.notes,
          hold: Duration(seconds: 5 + i),
          value: l.value,
          unit: l.unit,
          progress: progress ?? l.progress,
          color: colors[i],
          glyph: _glyphs[i],
          start: _starts[i],
          badge: badge,
          onTap: () => context.open(_routes[i]),
        );
    final money = ref
        .watch(unlockedFeaturesProvider)
        .contains(AscentFeature.money);
    final spent = money
        ? ref.watch(currentMonthSpendingStreamProvider).value ?? 0
        : 0.0;
    final cards = [
      for (final (i, l) in lines.take(3).indexed)
        // Spent this month in place of focus while Money is on.
        if (i == 2 && money)
          _RingCard(
            key: const ValueKey('home_ring_2'),
            label: 'spent',
            value: _compact(spent),
            unit: '',
            progress: 0,
            color: t.money,
            glyph: AscentGlyph.money,
            start: 'Log spending',
            onTap: () => context.open('/money'),
          )
        else
        // Water: slide sideways to add a glass at a time.
        if (i == 1)
          _WaterScrub(
            builder: (progress, badge) =>
                card(i, l, progress: progress, badge: badge),
          )
        else
          card(i, l),
    ];
    if (narrow) {
      return Column(
        children: [
          for (final c in cards)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: c),
        ],
      );
    }
    return Row(
      children: [
        for (final (i, c) in cards.indexed) ...[
          if (i > 0)
            SizedBox(
              height: 40,
              child: VerticalDivider(
                width: 1,
                thickness: 1,
                color: t.separator,
              ),
            ),
          Expanded(child: c),
        ],
      ],
    );
  }
}

class _RingCard extends StatelessWidget {
  const _RingCard({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.progress,
    required this.color,
    required this.glyph,
    required this.start,
    required this.onTap,
    this.badge,
    this.notes = const [],
    this.hold = const Duration(seconds: 5),
  });
  final String label, value, unit, start;

  /// Turned through with [label] on the card's live line.
  final List<String> notes;
  final Duration hold;

  /// A small pill over the card ("+500 ml" while scrubbing water).
  final String? badge;
  final double progress;
  final Color color;
  final AscentGlyph glyph;
  final VoidCallback onTap;

  /// Nothing yet: the ring shows its icon and the card says how to start.
  bool get _empty => value == '–';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: _empty ? '$label: $start' : '$label: $value$unit',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _content(context, t, still),
              if (badge case final b?)
                Positioned(
                  top: -6,
                  right: 0,
                  child: Container(
                    key: const ValueKey('home_ring_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      b,
                      style: AscentTextStyles.eyebrow.copyWith(
                        color: t.onAction,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, AscentTokens t, bool still) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_empty) ...[
        AscentIcon(glyph, size: 20, color: color),
        const SizedBox(height: 4),
        Text(
          start,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ] else
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: value),
              TextSpan(
                text: unit,
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelTertiary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.tabular(
            AscentTextStyles.bigNumber,
          ).copyWith(color: color == t.action ? t.label : color),
        ),
      const SizedBox(height: 2),
      Text(
        label,
        key: ValueKey('home_ring_live_$label'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AscentTextStyles.meta.copyWith(
          color: t.labelTertiary,
          fontSize: 12,
        ),
      ),
    ],
  );
}

/// Slide a finger sideways across the water card to add water a glass
/// (250 ml) at a time: a tick per glass, the ring previews the new total
/// and a pill shows how much. Letting go logs it once, with Undo. A tap
/// still opens Water.
class _WaterScrub extends ConsumerStatefulWidget {
  const _WaterScrub({required this.builder});

  /// Builds the card with the previewed ring progress and badge text.
  final Widget Function(double? progress, String? badge) builder;

  @override
  ConsumerState<_WaterScrub> createState() => _WaterScrubState();
}

class _WaterScrubState extends ConsumerState<_WaterScrub> {
  double _dx = 0;
  int _pending = 0;

  void _update(DragUpdateDetails d, double width) {
    _dx += d.delta.dx;
    final ml = waterScrubMl(_dx, width);
    if (ml != _pending) {
      AscentHaptics.selectionClick();
      setState(() => _pending = ml);
    }
  }

  Future<void> _log(int ml) async {
    if (ml <= 0) return;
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
    }
  }

  void _end() {
    final ml = _pending;
    setState(() {
      _dx = 0;
      _pending = 0;
    });
    _log(ml);
  }

  @override
  Widget build(BuildContext context) {
    final drank = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final goal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2000;
    return LayoutBuilder(
      builder: (context, box) => Semantics(
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Log 250 ml water'): () =>
              _log(250),
        },
        child: GestureDetector(
          key: const ValueKey('home_water_scrub'),
          onHorizontalDragStart: (_) => _dx = 0,
          onHorizontalDragUpdate: (d) => _update(d, box.maxWidth),
          onHorizontalDragEnd: (_) => _end(),
          onHorizontalDragCancel: _end,
          child: widget.builder(
            _pending == 0 || goal <= 0
                ? null
                : ((drank + _pending) / goal).clamp(0.0, 1.0),
            _pending == 0 ? null : '+$_pending ml',
          ),
        ),
      ),
    );
  }
}

/// Water a sideways slide of [dx] adds on a card [width] wide: a glass
/// (250 ml) for every quarter of the card, up to 2 litres. Sliding left
/// adds nothing.
int waterScrubMl(double dx, double width) {
  if (width <= 0 || dx <= 0) return 0;
  final glasses = (dx / (width / 4)).floor().clamp(0, 8);
  return glasses * 250;
}
