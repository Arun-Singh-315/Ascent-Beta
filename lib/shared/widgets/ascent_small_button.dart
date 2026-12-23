import '../../core/services/haptics.dart';
import 'ascent_press_feedback.dart';
import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/text_styles.dart';
import 'ascent_icon.dart';

/// How an [AscentSmallButton] looks.
enum AscentSmallButtonStyle {
  /// Filled navy: the one main action in a section.
  filled,

  /// A 1 pt edge, no fill: neutral actions next to the main one.
  plain,

  /// Outline: a transparent pill with an action-coloured edge and label
  /// ("Later", "Select", "Move to today"). Never bare text.
  ghost,

  /// On a dark navy surface: white fill, navy label (the main action).
  inverse,

  /// On a dark navy surface: a faint white edge, white label.
  inverseQuiet,
}

/// Home v7's small 32 pt button. The drawn shape is small; the tap area is
/// still at least 44 pt. Press scales to 0.97 with a light haptic.
class AscentSmallButton extends StatefulWidget {
  const AscentSmallButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.style = AscentSmallButtonStyle.plain,
    this.glyph,
    this.color,
    this.semanticLabel,
    this.expanded = false,
    this.wide = false,
  });

  const AscentSmallButton.filled({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.color,
    this.semanticLabel,
    this.expanded = false,
    this.wide = false,
  }) : style = AscentSmallButtonStyle.filled;

  const AscentSmallButton.ghost({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.color,
    this.semanticLabel,
    this.expanded = false,
    this.wide = false,
  }) : style = AscentSmallButtonStyle.ghost;

  final String label;
  final VoidCallback? onPressed;
  final AscentSmallButtonStyle style;
  final AscentGlyph? glyph;

  /// Overrides the label colour (for example danger red for Delete).
  final Color? color;
  final String? semanticLabel;

  /// Full width and 48 pt tall: the one main action at the bottom of a
  /// screen (onboarding). Same look, just bigger.
  final bool expanded;

  /// Full width at the normal small height (card actions).
  final bool wide;

  @override
  State<AscentSmallButton> createState() => _AscentSmallButtonState();
}

class _AscentSmallButtonState extends State<AscentSmallButton> {
  bool _down = false;

  /// Soft labels: medium weight, semi-bold only on the filled main action.
  TextStyle _labelStyle(Color fg) {
    final main =
        widget.style == AscentSmallButtonStyle.filled ||
        widget.style == AscentSmallButtonStyle.inverse;
    return (widget.expanded
            ? AscentTextStyles.label.copyWith(fontSize: 15)
            : AscentTextStyles.button.copyWith(fontSize: 13.5))
        .copyWith(
          color: fg,
          fontWeight: main ? FontWeight.w600 : FontWeight.w500,
        );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final (bg, fg, edge) = switch (widget.style) {
      AscentSmallButtonStyle.filled when dark => (
        _down
            ? CalmBluePalette.darkAction.withValues(alpha: 0.14)
            : Colors.transparent,
        CalmBluePalette.darkBtnPrimaryInk,
        CalmBluePalette.darkBtnPrimaryEdge,
      ),
      AscentSmallButtonStyle.filled => (t.actionFill, t.onAction, t.actionFill),
      AscentSmallButtonStyle.plain => (
        _down
            ? t.label.withValues(alpha: dark ? 0.06 : 0.04)
            : Colors.transparent,
        widget.color ?? (dark ? CalmBluePalette.darkBtnSecondaryInk : t.label),
        dark ? CalmBluePalette.darkBtnSecondaryEdge : t.separator,
      ),
      // A transparent pill with a clear action-coloured edge (Arun's call,
      // 15 Dec 2026: anything tappable looks like a button).
      AscentSmallButtonStyle.ghost => (
        _down ? t.actionTint : Colors.transparent,
        widget.color ?? (dark ? CalmBluePalette.darkBtnPrimaryInk : t.action),
        (widget.color ?? (dark ? CalmBluePalette.darkBtnPrimaryEdge : t.action))
            .withValues(alpha: dark ? .70 : .45),
      ),
      AscentSmallButtonStyle.inverse when dark => (
        _down
            ? CalmBluePalette.darkAction.withValues(alpha: 0.14)
            : Colors.transparent,
        CalmBluePalette.darkBtnPrimaryInk,
        CalmBluePalette.darkBtnPrimaryEdge,
      ),
      AscentSmallButtonStyle.inverse => (t.onAction, t.actionFill, t.onAction),
      AscentSmallButtonStyle.inverseQuiet => (
        Colors.transparent,
        t.onAction,
        t.onAction.withValues(alpha: .35),
      ),
    };
    final reduce = MediaQuery.disableAnimationsOf(context);
    final filled = widget.style == AscentSmallButtonStyle.filled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled
            ? (_) {
                // Felt as it goes down, like a real key.
                AscentHaptics.lightImpact();
                setState(() => _down = true);
              }
            : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                widget.onPressed!();
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: widget.expanded || widget.wide ? null : 1,
            heightFactor: 1,
            child: // Filled buttons stand up off the card (3D) and sink when pressed.
            filled && enabled
                ? AscentDepth(
                    pressed: _down,
                    color: bg,
                    radius: BorderRadius.circular(999),
                    child: AnimatedScale(
                      scale: _down && !reduce ? 0.95 : 1,
                      duration: Duration(milliseconds: _down ? 90 : 280),
                      curve: _down ? Curves.easeOut : Curves.easeOutBack,
                      child: Opacity(
                        opacity: enabled ? 1 : 0.4,
                        child: Container(
                          width: widget.expanded || widget.wide
                              ? double.infinity
                              : null,
                          alignment: widget.expanded || widget.wide
                              ? Alignment.center
                              : null,
                          constraints: BoxConstraints(
                            minHeight: widget.expanded ? 50 : 34,
                          ),
                          padding: EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: bg,
                            // Pill shaped: soft, round, clearly a button.
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: edge),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (widget.glyph != null) ...[
                                AscentIcon(widget.glyph!, size: 14, color: fg),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _labelStyle(fg),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : AnimatedScale(
                    scale: _down && !reduce ? 0.95 : 1,
                    duration: Duration(milliseconds: _down ? 90 : 280),
                    curve: _down ? Curves.easeOut : Curves.easeOutBack,
                    child: Opacity(
                      opacity: enabled ? 1 : 0.4,
                      child: Container(
                        width: widget.expanded || widget.wide
                            ? double.infinity
                            : null,
                        alignment: widget.expanded || widget.wide
                            ? Alignment.center
                            : null,
                        constraints: BoxConstraints(
                          minHeight: widget.expanded ? 50 : 34,
                        ),
                        padding: EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: bg,
                          // Pill shaped: soft, round, clearly a button.
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: edge),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (widget.glyph != null) ...[
                              AscentIcon(widget.glyph!, size: 14, color: fg),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                widget.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _labelStyle(fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
