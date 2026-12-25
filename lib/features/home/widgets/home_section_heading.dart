import 'package:flutter/material.dart';
import '../../../app/theme/color_tokens.dart';
import '../../../app/theme/home_design.dart';
import '../../../app/theme/text_styles.dart';

class HomeSectionHeading extends StatelessWidget {
  const HomeSectionHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.centered = false,
    this.leading,
    this.trailing,
    this.cutout = false,
    this.dotColor,
    this.titleColor,
    this.showIndicator = true,
    this.showDivider = false,
  });
  final String title;
  final String? subtitle;
  final bool centered;
  final bool cutout;
  final Widget? leading, trailing;
  final Color? dotColor;
  final Color? titleColor;
  final bool showIndicator;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final design = HomeDesign.of(context);
    final titleWidget = Text(
      title,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: AscentTextStyles.homeTitle.copyWith(
        color: titleColor ?? design.primaryText,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    );

    // Accent indicator to the left of title
    final effectiveDotColor = dotColor ?? context.accentPrimary;
    final labelContent = Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!centered && leading == null && dotColor != null && showIndicator)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: effectiveDotColor,
                  shape: BoxShape.circle,
                ),
              ),
              Flexible(child: titleWidget),
            ],
          )
        else
          titleWidget,
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: HomeType.supporting.copyWith(color: design.secondaryText),
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (centered)
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48),
              child: leading ?? const SizedBox(width: 48),
            )
          else
            ?leading,
          if (showDivider) ...[
            labelContent,
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                height: 1.0,
                color: (dotColor ?? design.separator).withValues(alpha: 0.22),
              ),
            ),
            const SizedBox(width: 12),
          ] else
            Expanded(
              child: cutout
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: labelContent,
                      ),
                    )
                  : labelContent,
            ),
          if (centered)
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48),
              child: trailing ?? const SizedBox(width: 48),
            )
          else
            ?trailing,
        ],
      ),
    );
  }
}

