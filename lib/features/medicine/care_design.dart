import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../shared/widgets/ascent_icon.dart';

/// Care Plan's unified visual primitives: clean Ascent surface cards with
/// hairline borders, restrained care-rose accents, and the minimal medical
/// cross (`+`) mark from `AscentGlyph.medicine`.
class CarePanel extends StatelessWidget {
  const CarePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.hero = false,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool hero;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(hero ? 22 : 20);
    final decoration = BoxDecoration(
      borderRadius: radius,
      border: Border.all(
        color: hero
            ? t.care.withValues(alpha: dark ? 0.28 : 0.18)
            : t.separator,
      ),
      gradient: hero
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(
                  t.care.withValues(alpha: dark ? 0.14 : 0.08),
                  t.surface,
                ),
                Color.alphaBlend(
                  t.action.withValues(alpha: dark ? 0.08 : 0.04),
                  t.surface,
                ),
              ],
            )
          : null,
      color: hero ? null : t.surface,
    );
    return Container(
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
            ),
    );
  }
}

/// The Care Plan feature badge: minimal rounded medical cross (`+`).
class CareMark extends StatelessWidget {
  const CareMark({super.key, this.size = 40, this.color, this.filled = false});
  final double size;
  final Color? color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = color ?? t.care;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? tint : tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.30),
        border: filled
            ? null
            : Border.all(color: tint.withValues(alpha: 0.22), width: 1),
      ),
      alignment: Alignment.center,
      child: AscentIcon(
        AscentGlyph.medicine,
        size: size * 0.56,
        color: filled ? t.onAction : tint,
      ),
    );
  }
}

class CareIcon extends StatelessWidget {
  const CareIcon(
    this.icon, {
    super.key,
    this.size = 38,
    this.muted = false,
    this.color,
  });
  final IconData icon;
  final double size;
  final bool muted;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = muted ? t.labelTertiary : (color ?? t.care);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: Icon(icon, size: size * 0.50, color: tint),
    );
  }
}

class CarePill extends StatelessWidget {
  const CarePill(this.label, {super.key, this.icon, this.color});
  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = color ?? t.labelSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color == null ? t.recessed : tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: tint),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.caption.copyWith(
                color: tint,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CareSectionHeading extends StatelessWidget {
  const CareSectionHeading(
    this.title, {
    super.key,
    this.icon,
    this.count,
    this.trailing,
  });
  final String title;
  final IconData? icon;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.s4, 18, AppSpace.s4, 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: t.labelSecondary),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.eyebrow.copyWith(
                color: t.labelSecondary,
                letterSpacing: 0.85,
              ),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: t.recessed,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: AscentTextStyles.caption.copyWith(
                  color: t.labelSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}
