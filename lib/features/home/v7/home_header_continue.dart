import 'package:flutter/material.dart';

import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/media/continue_items.dart';
import '../../../shared/icons/app_icons.dart';

/// Slim unified **“Back to it”** resume strip placed inside the Home header
/// card — covers external media (48h) + Library docs (7d, with progress) +
/// paused Focus sessions, with per-item dismiss & Pin.
class HeaderBackToItCard extends StatelessWidget {
  const HeaderBackToItCard({
    super.key,
    required this.rimColor,
    required this.item,
    required this.extraCount,
    required this.ago,
    required this.onResume,
    required this.onOpenAll,
    required this.onLongPress,
    required this.onDismiss,
  });

  final Color rimColor;
  final ContinueItem item;
  final int extraCount;
  final String ago;
  final VoidCallback onResume;
  final VoidCallback onOpenAll;
  final VoidCallback onLongPress;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final icon = switch (item.kind) {
      ContinueKind.media => AppIcons.playArrow,
      ContinueKind.library => AppIcons.menuBook,
      ContinueKind.focus => AppIcons.timer,
    };
    final actionLabel = item.kind == ContinueKind.media ? 'Resume' : 'Open';
    final eyebrow = [
      'BACK TO IT',
      if (item.pinned) 'PINNED',
      ago.toUpperCase(),
      if (extraCount > 0) '+$extraCount MORE',
    ].join(' · ');

    return InkWell(
      key: const ValueKey('home_header_back_to_it'),
      borderRadius: BorderRadius.circular(18),
      onTap: extraCount > 0 ? onOpenAll : onResume,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: rimColor.withValues(alpha: 0.65), width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileActive,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: ink),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: muted,
                      fontSize: 9.6,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (item.subtitle.isNotEmpty)
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: soft,
                        fontSize: 11.2,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onResume,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4.5,
                ),
                decoration: BoxDecoration(
                  color: CalmBluePalette.glassHeaderTileActive,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: rimColor.withValues(alpha: 0.6),
                    width: 1,
                  ),
                ),
                child: Text(
                  actionLabel,
                  style: AscentTextStyles.meta.copyWith(
                    color: ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: onDismiss,
              child: Icon(AppIcons.close, size: 14, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
