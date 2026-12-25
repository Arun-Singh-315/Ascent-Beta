import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/travel_split.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../bill_sheet.dart';
import '../travel_ui.dart';

/// Pure Haversine distance in km for showing distance from a trip's saved stay
/// or arrival station to any stop or place.
double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

String formatKmShort(double km) => km < 1
    ? '${(km * 1000).round()} m'
    : '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';

/// Clean wizard/page top bar: `‹ Back` · optional center pill · optional step
/// text (`1 of 4`, `2 of 4`, ...). Intentionally has **no** redundant slim
/// progress line underneath.
class TravelV2TopBar extends StatelessWidget {
  const TravelV2TopBar({
    super.key,
    this.backLabel = 'Back',
    this.onBack,
    this.centerLabel,
    this.trailing,
    this.trailingText,
  });

  final String backLabel;
  final VoidCallback? onBack;
  final String? centerLabel;
  final Widget? trailing;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        AppSpace.s8,
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: backLabel,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
              child: Container(
                constraints: const BoxConstraints(minHeight: 38, minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: dark ? Colors.transparent : p.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.arrowBackIosNew, size: 13, color: p.ink),
                    const SizedBox(width: 2),
                    Text(
                      backLabel,
                      style: AscentTextStyles.meta.copyWith(
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (centerLabel != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: dark ? p.card : p.card.withValues(alpha: .72),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.line),
                  ),
                  child: Text(
                    centerLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ] else
            const Spacer(),
          if (trailing != null)
            trailing!
          else if (trailingText != null)
            Text(
              trailingText!,
              style: AscentTextStyles.meta.copyWith(
                fontWeight: FontWeight.w700,
                color: p.soft,
                fontSize: 12.5,
              ),
            )
          else
            const SizedBox(width: 44),
        ],
      ),
    );
  }
}

/// Compact full-width dark slate header bar used on Trip Home, Live Trip Mode,
/// and Past Trip Detail — replaces giant 32% photo banners so content fits
/// cleanly above the fold.
class TravelV2HeaderBar extends StatelessWidget {
  const TravelV2HeaderBar({
    super.key,
    required this.title,
    this.subtitle,
    this.backLabel = 'Travel',
    this.onBack,
    this.badge,
    this.trailingAction,
    this.onMore,
  });

  final String title;
  final String? subtitle;
  final String backLabel;
  final VoidCallback? onBack;
  final Widget? badge;
  final Widget? trailingAction;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.paddingOf(context).top;
    // Proper full-width dark header palette grounded in theme tokens.
    final bg = dark ? t.raised : t.action;
    final ink = dark ? t.label : t.onAction;
    final inkSoft = dark ? t.labelSecondary : t.onAction.withValues(alpha: .78);
    final ring = dark ? t.separator : t.onAction.withValues(alpha: .26);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        AppSpace.s20,
        topPad + 8,
        AppSpace.s20,
        AppSpace.s16,
      ),
      decoration: BoxDecoration(
        color: bg,
        border: dark
            ? Border(bottom: BorderSide(color: t.separator, width: 1))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onBack ?? () => Navigator.of(context).maybePop(),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 34,
                    minWidth: 44,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: ring),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.arrowBackIosNew, size: 12, color: ink),
                      const SizedBox(width: 2),
                      Text(
                        backLabel,
                        style: AscentTextStyles.meta.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (trailingAction != null) ...[
                trailingAction!,
                if (onMore != null) const SizedBox(width: 8),
              ],
              if (onMore != null)
                Semantics(
                  button: true,
                  label: 'More options',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onMore,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: ring),
                      ),
                      child: Icon(AppIcons.moreHoriz, size: 18, color: ink),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.screenTitle.copyWith(
                        color: ink,
                        fontSize: 27,
                        height: 1.08,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: inkSoft,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (badge != null) ...[const SizedBox(width: 10), badge!],
            ],
          ),
        ],
      ),
    );
  }
}

class TravelV2SectionLabel extends StatelessWidget {
  const TravelV2SectionLabel(
    this.text, {
    super.key,
    this.trailing,
    this.onTrailing,
    this.amber = false,
  });

  final String text;
  final String? trailing;
  final VoidCallback? onTrailing;
  final bool amber;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.eyebrow.copyWith(
                fontSize: 11,
                letterSpacing: .8,
                color: amber ? p.honeyInk : p.soft,
              ),
            ),
          ),
          if (trailing != null)
            InkWell(
              onTap: onTrailing,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  trailing!,
                  style: AscentTextStyles.meta.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: onTrailing != null ? p.ink : p.leafInk,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class TravelV2Card extends StatelessWidget {
  const TravelV2Card({
    super.key,
    required this.child,
    this.padding,
    this.borderColor,
    this.backgroundColor,
    this.radius = 18,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;
  final Color? backgroundColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? p.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? p.line),
      ),
      child: child,
    );
  }
}

/// Primary/secondary button respecting Ascent's dark-mode restraint rule:
/// solid slate-action fill in Light mode; transparent-inner bordered button
/// with zero glare/shadow in Dark mode.
class TravelV2Button extends StatelessWidget {
  const TravelV2Button(
    this.label, {
    super.key,
    required this.onTap,
    this.primary = true,
    this.compact = false,
    this.icon,
    this.accentLeaf = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool compact;
  final IconData? icon;
  final bool accentLeaf;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = context.travel;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final disabled = onTap == null;

    final Color bg;
    final Color border;
    final Color fg;

    if (primary) {
      if (dark) {
        bg = accentLeaf
            ? p.leaf.withValues(alpha: .14)
            : t.action.withValues(alpha: .12);
        border = accentLeaf ? p.leaf : t.action;
        fg = accentLeaf ? p.leafInk : t.label;
      } else {
        bg = t.action;
        border = t.action;
        fg = t.onAction;
      }
    } else {
      bg = Colors.transparent;
      border = p.line;
      fg = p.ink;
    }

    return Opacity(
      opacity: disabled ? .45 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(compact ? 11 : 14),
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 38 : 48),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 12 : 16,
              vertical: compact ? 8 : 12,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(compact ? 11 : 14),
              border: Border.all(
                color: border,
                width: primary && dark ? 1.2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: compact ? 15 : 17, color: fg),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.button.copyWith(
                      color: fg,
                      fontSize: compact ? 12.5 : 14.5,
                      fontWeight: FontWeight.w600,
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

/// Deterministic Netflix-style rounded-square profile avatar. Uses only muted
/// theme-derived tones + clean geometric portrait glyphs (no external assets,
/// zero DB migrations required).
class TravelV2Avatar extends StatelessWidget {
  const TravelV2Avatar({
    super.key,
    required this.name,
    this.seed,
    this.size = 40,
    this.selected = false,
    this.showCheck = false,
    this.dimmed = false,
    this.styleIndex,
  });

  final String name;
  final String? seed;
  final double size;
  final bool selected;
  final bool showCheck;
  final bool dimmed;
  final int? styleIndex;

  static int pickIndex(String key) {
    var h = 0;
    for (final c in key.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h % 5;
  }

  /// Palette derived cleanly from `AscentTokens` & `TravelPalette` accents
  /// (slate, leaf, clay, honey, dusk) — zero hardcoded hex literals in features.
  static Color colorFor(BuildContext context, int idx) {
    final t = context.tokens;
    final p = context.travel;
    return switch (idx % 5) {
      0 => t.action,
      1 => p.leaf,
      2 => p.clay,
      3 => p.honeyInk,
      _ => t.labelSecondary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final idx = styleIndex ?? pickIndex((seed ?? name).toLowerCase());
    final bg = colorFor(context, idx);
    final radius = size * 0.28;
    final fg = p.card;

    return Opacity(
      opacity: dimmed ? .42 : 1,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            padding: selected ? const EdgeInsets.all(2.5) : EdgeInsets.zero,
            decoration: selected
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(radius + 3),
                    border: Border.all(color: p.leaf, width: 1.8),
                  )
                : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: CustomPaint(
                size: Size.square(size),
                painter: _AvatarGlyphPainter(bg: bg, fg: fg, variant: idx % 5),
              ),
            ),
          ),
          if (showCheck)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: p.leaf,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.page, width: 1.8),
                ),
                child: Icon(AppIcons.check, size: 11, color: p.card),
              ),
            ),
        ],
      ),
    );
  }
}

class _AvatarGlyphPainter extends CustomPainter {
  const _AvatarGlyphPainter({
    required this.bg,
    required this.fg,
    required this.variant,
  });

  final Color bg;
  final Color fg;
  final int variant;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 64.0;
    canvas.scale(s, s);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 64, 64), Paint()..color = bg);

    final fill = Paint()..color = fg.withValues(alpha: .92);
    final cut = Paint()
      ..color = bg
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;

    // Shoulders
    final shoulders = Path()
      ..moveTo(14, 58)
      ..quadraticBezierTo(17, 38, 32, 38)
      ..quadraticBezierTo(47, 38, 50, 58)
      ..close();
    canvas.drawPath(shoulders, fill);

    // Head
    canvas.drawCircle(const Offset(32, 24), 10.2, fill);

    switch (variant) {
      case 0: // Calm minimal
        canvas.drawCircle(
          const Offset(32, 48),
          2.2,
          Paint()..color = bg.withValues(alpha: .72),
        );
      case 1: // Glasses
        canvas.drawCircle(const Offset(27.5, 23.5), 3.1, cut);
        canvas.drawCircle(const Offset(36.5, 23.5), 3.1, cut);
        canvas.drawLine(
          const Offset(30.6, 23.5),
          const Offset(33.4, 23.5),
          cut,
        );
      case 2: // Smile
        canvas.drawCircle(const Offset(28.5, 22.3), 1.4, Paint()..color = bg);
        canvas.drawCircle(const Offset(35.5, 22.3), 1.4, Paint()..color = bg);
        final smile = Path()
          ..moveTo(27.5, 27.2)
          ..quadraticBezierTo(32, 30.8, 36.5, 27.2);
        canvas.drawPath(smile, cut);
      case 3: // Hat
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(16, 17.5, 32, 3.6),
            const Radius.circular(2),
          ),
          fill,
        );
        canvas.drawOval(const Rect.fromLTWH(19, 10, 26, 11), fill);
      default: // Scarf arc
        final scarf = Path()
          ..moveTo(21, 42)
          ..quadraticBezierTo(32, 47, 43, 42);
        canvas.drawPath(scarf, cut..strokeWidth = 2.6);
    }
  }

  @override
  bool shouldRepaint(_AvatarGlyphPainter old) =>
      old.bg != bg || old.fg != fg || old.variant != variant;
}

/// Compact boarding-pass card used on Bookings Summary and Live Trip Mode.
class TravelV2BoardingCard extends StatelessWidget {
  const TravelV2BoardingCard({
    super.key,
    required this.booking,
    this.badge,
    this.onTap,
    this.onCopyPnr,
    this.onOpenPdf,
  });

  final BookingView booking;
  final String? badge;
  final VoidCallback? onTap;
  final VoidCallback? onCopyPnr;
  final VoidCallback? onOpenPdf;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final b = booking;
    final from = (b.row.fromPlace ?? '').trim();
    final to = (b.row.toPlace ?? '').trim();
    final hasFile = b.files.isNotEmpty;
    final pnr = (b.row.ref ?? '').trim();
    final seats = b.seats
        .map(
          (s) => [
            s.coach,
            s.seat,
          ].whereType<String>().where((v) => v.isNotEmpty).join(' '),
        )
        .where((s) => s.isNotEmpty)
        .join(', ');

    return TravelV2Card(
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      (badge ?? b.kind.name).toUpperCase(),
                      style: AscentTextStyles.meta.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .7,
                        color: p.leafInk,
                      ),
                    ),
                  ),
                  Text(
                    DateFormat('EEE d MMM').format(b.row.startAt),
                    style: AscentTextStyles.meta.copyWith(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w600,
                      color: p.soft,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        from.isEmpty ? b.row.title : from,
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: p.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (b.row.startTimed)
                        Text(
                          DateFormat('HH:mm').format(b.row.startAt),
                          style: AscentTextStyles.meta.copyWith(
                            fontSize: 11.2,
                            color: p.soft,
                          ),
                        ),
                    ],
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        children: [
                          Text(
                            b.row.number ?? b.row.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              fontSize: 10.8,
                              fontWeight: FontWeight.w600,
                              color: p.soft,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Divider(height: 1, thickness: 1, color: p.line),
                        ],
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        to.isEmpty ? 'Arrival' : to,
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: p.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (b.row.endAt != null && b.row.endTimed)
                        Text(
                          DateFormat('HH:mm').format(b.row.endAt!),
                          style: AscentTextStyles.meta.copyWith(
                            fontSize: 11.2,
                            color: p.soft,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: p.page.withValues(alpha: .55),
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        if (pnr.isNotEmpty) 'PNR $pnr',
                        if (seats.isNotEmpty) seats,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        fontSize: 11,
                        color: p.soft,
                      ),
                    ),
                  ),
                  if (onCopyPnr != null && pnr.isNotEmpty) ...[
                    _TinyBorderTag('Copy', onTap: onCopyPnr!),
                    const SizedBox(width: 6),
                  ],
                  if (onOpenPdf != null && hasFile)
                    _TinyBorderTag('PDF ›', leaf: true, onTap: onOpenPdf!)
                  else if (hasFile)
                    Text(
                      'PDF ✓',
                      style: AscentTextStyles.meta.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.leafInk,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TinyBorderTag extends StatelessWidget {
  const _TinyBorderTag(this.label, {required this.onTap, this.leaf = false});
  final String label;
  final VoidCallback onTap;
  final bool leaf;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: leaf ? p.leaf : p.line),
        ),
        child: Text(
          label,
          style: AscentTextStyles.meta.copyWith(
            fontSize: 10.8,
            fontWeight: FontWeight.w600,
            color: leaf ? p.leafInk : p.ink,
          ),
        ),
      ),
    );
  }
}

/// Explicit 1-line Quick Add Bill card on Trip Home. Never silently guesses
/// payer or split: shows the active `Paid by` pill + tappable crew avatars +
/// live `₹X each` math *before* tapping **Add**.
class TravelV2QuickAddBill extends ConsumerStatefulWidget {
  const TravelV2QuickAddBill({super.key, required this.trip});

  final TripView trip;

  @override
  ConsumerState<TravelV2QuickAddBill> createState() =>
      _TravelV2QuickAddBillState();
}

class _TravelV2QuickAddBillState extends ConsumerState<TravelV2QuickAddBill> {
  final _amount = TextEditingController();
  final _title = TextEditingController();
  String? _paidBy;
  final Set<String> _skipped = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _paidBy = widget.trip.me?.id ?? widget.trip.people.firstOrNull?.id;
  }

  @override
  void didUpdateWidget(covariant TravelV2QuickAddBill oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.trip.people.map((p) => p.id).toSet();
    if (_paidBy == null || !ids.contains(_paidBy)) {
      _paidBy = widget.trip.me?.id ?? widget.trip.people.firstOrNull?.id;
    }
    _skipped.removeWhere((id) => !ids.contains(id));
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    super.dispose();
  }

  double? _parseAmount() =>
      double.tryParse(_amount.text.replaceAll(RegExp(r'[₹,\s]'), ''));

  Future<void> _pickPayer(List<TripPersonRow> people) async {
    if (people.length <= 1) return;
    if (people.length == 2) {
      final i = people.indexWhere((p) => p.id == _paidBy);
      setState(() => _paidBy = people[(i + 1) % 2].id);
      return;
    }
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Who paid?',
      actions: [
        for (final person in people)
          AscentAction(
            person.id,
            person.isMe ? 'You (${person.name})' : person.name,
            person.id == _paidBy ? AppIcons.check : AppIcons.person,
          ),
      ],
    );
    if (pick != null && mounted) setState(() => _paidBy = pick);
  }

  Future<void> _save() async {
    final raw = _parseAmount();
    if (raw == null || raw <= 0) {
      AscentSnackBar.show(context, message: 'Enter an amount first.');
      return;
    }
    final title = _title.text.trim().isEmpty
        ? 'Trip spend'
        : _title.text.trim();
    final included = widget.trip.people
        .where((p) => !_skipped.contains(p.id))
        .map((p) => p.id)
        .toList();
    if (included.isEmpty) {
      AscentSnackBar.show(context, message: 'Pick at least one person.');
      return;
    }
    setState(() => _saving = true);
    try {
      final svc = ref.read(travelServiceProvider);
      final guessedCat = guessBillCategory(title);
      final id = await svc.addBill(
        tripId: widget.trip.id,
        title: title,
        amount: raw,
        paidBy: _paidBy,
        category: guessedCat,
        sharedWith: included,
        splitMode: SplitMode.equal,
      );
      if (!mounted) return;
      AscentHaptics.lightImpact();
      _amount.clear();
      _title.clear();
      setState(() => _skipped.clear());
      AscentSnackBar.undo(
        context,
        message: 'Saved ${rupees(raw)} · $title (${included.length} split)',
        onUndo: () => svc.deleteBill(id),
      );
    } catch (e) {
      if (mounted) AscentSnackBar.error(context, message: '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final people = widget.trip.people;
    final payer =
        people.where((x) => x.id == _paidBy).firstOrNull ?? people.firstOrNull;
    final included = people.where((x) => !_skipped.contains(x.id)).toList();
    final amountVal = _parseAmount();
    final perPerson =
        (amountVal != null && amountVal > 0 && included.isNotEmpty)
        ? amountVal / included.length
        : null;

    return TravelV2Card(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Quick add bill',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: p.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => showBillSheet(
                  context,
                  tripId: widget.trip.id,
                  title: _title.text.trim(),
                  initialAmount: amountVal != null && amountVal > 0
                      ? amountVal
                      : null,
                  initialPaidBy: _paidBy,
                  initialShared: included.isNotEmpty
                      ? included.map((e) => e.id).toSet()
                      : null,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.line),
                  ),
                  child: Text(
                    'Full split ›',
                    style: AscentTextStyles.meta.copyWith(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              SizedBox(
                width: 98,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: p.page,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.line),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '₹',
                        style: AscentTextStyles.body.copyWith(
                          color: p.soft,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('trip_quick_bill_amount'),
                          controller: _amount,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          style: AscentTextStyles.body.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                          ),
                          decoration: InputDecoration(
                            hintText: '0',
                            hintStyle: TextStyle(color: p.soft),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            errorBorder: InputBorder.none,
                            focusedErrorBorder: InputBorder.none,
                            filled: false,
                            fillColor: Colors.transparent,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: p.page,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.line),
                  ),
                  alignment: Alignment.centerLeft,
                  child: TextField(
                    key: const ValueKey('trip_quick_bill_title'),
                    controller: _title,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    style: AscentTextStyles.body.copyWith(
                      color: p.ink,
                      fontSize: 13.5,
                    ),
                    decoration: InputDecoration(
                      hintText: 'What for? e.g. Chai',
                      hintStyle: TextStyle(color: p.soft, fontSize: 13),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      filled: false,
                      fillColor: Colors.transparent,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (people.length > 1) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.page.withValues(alpha: .72),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.line),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(
                        'Paid by',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      if (payer != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _pickPayer(people),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(3, 3, 9, 3),
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: p.line),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TravelV2Avatar(
                                  name: payer.name,
                                  seed: payer.id,
                                  size: 20,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  payer.isMe ? 'You ▾' : '${payer.name} ▾',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: p.ink,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        'Split',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.end,
                          children: [
                            for (final person in people)
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(() {
                                  if (_skipped.contains(person.id)) {
                                    _skipped.remove(person.id);
                                  } else if (included.length > 1) {
                                    _skipped.add(person.id);
                                  } else {
                                    AscentSnackBar.show(
                                      context,
                                      message: 'At least one person must share the bill.',
                                    );
                                  }
                                }),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    3,
                                    2.5,
                                    8,
                                    2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _skipped.contains(person.id)
                                        ? Colors.transparent
                                        : p.leaf.withValues(alpha: .12),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: _skipped.contains(person.id)
                                          ? p.line
                                          : p.leaf,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TravelV2Avatar(
                                        name: person.name,
                                        seed: person.id,
                                        size: 18,
                                        dimmed: _skipped.contains(person.id),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        person.isMe ? 'You' : person.name,
                                        style: AscentTextStyles.meta.copyWith(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: _skipped.contains(person.id)
                                              ? p.soft
                                              : p.leafInk,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      perPerson != null
                          ? '${rupees(perPerson)} each · ${included.length} ${included.length == 1 ? 'person' : 'people'}'
                          : people.length > 1
                          ? 'Veg / Non-veg / Drinks? Use Full split ›'
                          : 'Track your trip spend in one tap',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: perPerson != null ? p.ink : p.soft,
                        fontSize: 11.4,
                        fontWeight: perPerson != null
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TravelV2Button(
                _saving ? 'Saving…' : 'Add',
                key: const ValueKey('trip_quick_bill_save'),
                compact: true,
                accentLeaf: true,
                onTap: _saving ? null : _save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
