import '../../../core/services/haptics.dart';

import 'package:flutter/material.dart';
import 'home_region.dart';
import '../../rituals/home_ritual_row.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_press_feedback.dart';
import '../../../shared/widgets/live_rotator.dart';
import '../model/home_day_provider.dart';
import '../widgets/home_now_card.dart';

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
  if (on.contains(AscentFeature.care)) ...[
    HomeAppShortcut(
      'medicine',
      'Medicine',
      AppIcons.medicationFill,
      t.care,
      '/medicine',
    ),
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

/// A row of soft 3D app icons, one per feature you use. Spread evenly when
/// they fit; scrolls sideways when there are more.
class HomeAppRow extends ConsumerWidget {
  const HomeAppRow({super.key});

  static const _minItem = 68.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final items = homeAppShortcuts(
      t,
      ref.watch(unlockedFeaturesProvider),
      dark: Theme.of(context).brightness == Brightness.dark,
    );
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final fits = items.length * _minItem <= box.maxWidth;
        final width = fits ? box.maxWidth / items.length : _minItem;
        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final s in items)
              SizedBox(
                width: width,
                child: _AppIcon(shortcut: s),
              ),
          ],
        );
        return KeyedSubtree(
          key: const ValueKey('home_apps'),
          child: fits
              ? row
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  clipBehavior: Clip.none,
                  child: row,
                ),
        );
      },
    );
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.shortcut});
  final HomeAppShortcut shortcut;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: shortcut.label,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('home_app_${shortcut.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AscentHaptics.selectionClick();
          context.open(shortcut.route);
        },
        child: AscentPressFeedback(
          child: Column(
            children: [
              AppIcon3D(icon: shortcut.icon, color: shortcut.color),
              const SizedBox(height: 7),
              Text(
                shortcut.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A soft, toy-like 3D tile: a lit top, a shaded base, a coloured shadow
/// under it and a white glyph with a little depth.
class AppIcon3D extends StatelessWidget {
  const AppIcon3D({
    super.key,
    this.icon,
    this.glyph,
    required this.color,
    this.size = 52,
  }) : assert(icon != null || glyph != null);
  final IconData? icon;

  /// Ascent's own drawn glyph, used instead of [icon] when set.
  final AscentGlyph? glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Dark mode's feature colours are already light, so lift them less and
    // shade them more, or the tiles turn pastel.
    final light = Color.lerp(color, t.onAction, dark ? .08 : .30)!;
    final deep = Color.lerp(
      color,
      CalmBluePalette.summaryBottom,
      dark ? .5 : .22,
    )!;
    final radius = BorderRadius.circular(size * .32);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, color, deep],
          stops: const [0, .55, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: dark ? .25 : .38),
            blurRadius: 14,
            spreadRadius: -4,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // The lit top: a soft sheen over the upper half.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [
                    t.onAction.withValues(alpha: .28),
                    t.onAction.withValues(alpha: 0),
                  ],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: deep.withValues(alpha: .55),
                    width: 2.5,
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: glyph != null
                ? AscentIcon(glyph!, size: size * .5, color: t.onAction)
                : Icon(
                    icon,
                    size: size * .46,
                    color: t.onAction,
                    shadows: [
                      Shadow(
                        color: deep.withValues(alpha: .6),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// The top of Home, in one bordered white-gradient card (the user's call,
/// Dec 2026): "Good evening, Arun", what to do now with its one main
/// button, any rituals, then three numbers (left today, water, spent) that
/// each open their screen. Nothing floats loose on the page.
class HomeNowPanel extends ConsumerWidget {
  const HomeNowPanel({super.key, this.name = ''});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final period = ref.watch(homePeriodProvider);
    final first = name.trim().split(RegExp(r'\s+')).first;
    final who = first.isEmpty
        ? ''
        : ', ${first[0].toUpperCase()}${first.substring(1)}';
    return Container(
      key: const ValueKey('home_now_panel'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      decoration: homeCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              '${greetingFor(period)}$who',
              key: const ValueKey('home_headline'),
              style: AscentTextStyles.hello.copyWith(color: t.labelSecondary),
            ),
          ),
          const SizedBox(height: 6),
          const HomeNowCard(bare: true),
          const HomeRitualRow(),
          const SizedBox(height: 12),
          Divider(height: 1, thickness: 1, color: t.separator),
          const SizedBox(height: 6),
          const HomeRingCards(),
        ],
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
      // A live line: the card's name, then what else it knows, in turn.
      LiveRotator(
        key: ValueKey('home_ring_live_$label'),
        hold: hold,
        dots: false,
        tappable: false,
        alignment: Alignment.centerLeft,
        children: [
          for (final line in [label, ...notes])
            Text(
              line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: line == label ? t.labelTertiary : color,
                fontSize: 12,
                fontWeight: line == label ? null : FontWeight.w600,
              ),
            ),
        ],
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
