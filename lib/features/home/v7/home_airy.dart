import '../../../core/services/haptics.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/brand_palette.dart';
import '../../../app/theme/chat_palette.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_card.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_press_feedback.dart';
import '../../capture/capture_sheet.dart';
import '../model/home_day_provider.dart';
import '../widgets/home_now_card.dart';

/// Home's capture box: tap anywhere to add a to-do, thought or spend
/// (quick capture), or the Riya button to ask the assistant.
class HomeAskPill extends ConsumerWidget {
  const HomeAskPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = _dark(context);
    final name = ref.watch(assistantNameProvider);
    const radius = BorderRadius.all(Radius.circular(24));
    return Semantics(
      button: true,
      label: 'Add anything',
      child: AscentPressFeedback(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: ChatPalette.of(context).cardShadow(dark),
          ),
          child: Material(
            color: t.surface,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: t.separator),
            ),
            child: InkWell(
              key: const ValueKey('home_ask'),
              borderRadius: radius,
              onTap: () {
                AscentHaptics.selectionClick();
                showCaptureSheet(context);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: t.actionTint,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(AppIcons.add, size: 20, color: t.action),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Add anything',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          Text(
                            'e.g. Call mom at 6',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Ask $name',
                      child: Semantics(
                        button: true,
                        label: 'Ask $name',
                        child: GestureDetector(
                          key: const ValueKey('home_ask_assistant'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            AscentHaptics.selectionClick();
                            context.open(AscentTabs.assistant);
                          },
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: const BoxDecoration(
                              borderRadius: BorderRadius.all(
                                Radius.circular(999),
                              ),
                              gradient: LinearGradient(
                                colors: [
                                  BrandPalette.assistantIndigo,
                                  BrandPalette.assistantViolet,
                                  BrandPalette.assistantPink,
                                ],
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  AppIcons.sparkleFill,
                                  size: 18,
                                  color: t.onAction,
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 80,
                                  ),
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.label.copyWith(
                                      color: t.onAction,
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
      ),
    );
  }
}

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

/// What to do now, on its own deep-blue card with one main button.
class HomeNowPanel extends StatelessWidget {
  const HomeNowPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const ValueKey('home_now_panel'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [
                  CalmBluePalette.darkSummaryTop,
                  CalmBluePalette.darkSummaryBottom,
                ]
              : const [
                  CalmBluePalette.summaryTop,
                  CalmBluePalette.summaryBottom,
                ],
        ),
        border: dark ? Border.all(color: CalmBluePalette.summaryEdge) : null,
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                  color: CalmBluePalette.summaryShadow,
                  blurRadius: 26,
                  spreadRadius: -14,
                  offset: Offset(0, 12),
                ),
              ],
      ),
      child: const HomeNowCard(onNavy: true),
    );
  }
}

/// Three small cards with a ring each: things done, water, focus. Each
/// opens its feature.
class HomeRingCards extends ConsumerWidget {
  const HomeRingCards({super.key});

  static const _routes = [AscentTabs.things, '/hydration', '/focus'];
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
          value: l.value,
          unit: l.unit,
          progress: progress ?? l.progress,
          color: colors[i],
          glyph: _glyphs[i],
          start: _starts[i],
          badge: badge,
          onTap: () => context.open(_routes[i]),
        );
    final cards = [
      for (final (i, l) in lines.take(3).indexed)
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
          if (i > 0) const SizedBox(width: 10),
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
  });
  final String label, value, unit, start;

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
      child: AscentCard.solid(
        onTap: onTap,
        radius: 20,
        hasBorder: false,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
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
                    style: AscentTextStyles.eyebrow.copyWith(color: t.onAction),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, AscentTokens t, bool still) => Column(
    children: [
      SizedBox(
        width: 46,
        height: 46,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: progress.clamp(0.0, 1.0)),
          duration: Duration(milliseconds: still ? 0 : 600),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => CustomPaint(
            painter: _RingPainter(v, color),
            child: _empty
                ? Center(child: AscentIcon(glyph, size: 20, color: color))
                : null,
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (_empty)
        Text(
          start,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.label.copyWith(color: color, fontSize: 14),
        )
      else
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
          style: AscentTextStyles.value.copyWith(color: t.label, fontSize: 17),
        ),
      const SizedBox(height: 2),
      Text(
        label,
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

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color);
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final center = size.center(Offset.zero);
    final r = size.width / 2 - stroke / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, r, paint..color = color.withValues(alpha: .16));
    if (value > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -math.pi / 2,
        2 * math.pi * value,
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color;
}
