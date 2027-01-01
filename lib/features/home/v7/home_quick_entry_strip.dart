import 'package:flutter/material.dart';

import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';

/// Crisp, 1-tap quick data entry strip sitting directly inside the Home header:
/// opens global Capture (typed or immediate voice dictation) or the morning
/// check-in flow.
class HomeQuickEntryStrip extends StatelessWidget {
  const HomeQuickEntryStrip({
    super.key,
    required this.rimColor,
    required this.onQuickCapture,
    required this.onVoiceCapture,
    required this.onCheckIn,
  });

  final Color rimColor;
  final VoidCallback onQuickCapture;
  final VoidCallback onVoiceCapture;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 340;
    final scaled = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    final compactCheckIn = narrow || scaled;

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: 'Quick log anything',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('home_quick_capture_bar'),
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                AscentHaptics.selectionClick();
                onQuickCapture();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: CalmBluePalette.glassHeaderPanelFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: rimColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        AppIcons.addCircleOutline,
                        size: 17,
                        color: CalmBluePalette.glassStatusLive,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Log spend, task or note…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: CalmBluePalette.glassHeaderInkSoft,
                            fontSize: 12.6,
                            fontWeight: FontWeight.w500,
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
        const SizedBox(width: 7),
        Semantics(
          button: true,
          label: 'Quick log with voice',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('home_quick_voice_btn'),
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              AscentHaptics.selectionClick();
              onVoiceCapture();
            },
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderPanelFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: rimColor),
              ),
              child: Icon(
                AppIcons.micNone,
                size: 19,
                color: CalmBluePalette.glassHeaderInk,
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Semantics(
          button: true,
          label: 'Open morning check-in',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('home_quick_checkin_btn'),
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              AscentHaptics.selectionClick();
              onCheckIn();
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: 44,
                minWidth: compactCheckIn ? 44 : 0,
                maxWidth: compactCheckIn ? 44 : 124,
              ),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compactCheckIn ? 0 : 11,
                  vertical: 10,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: CalmBluePalette.glassHeaderTileActive,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: rimColor),
                ),
                child: compactCheckIn
                    ? Icon(
                        AppIcons.sparkleFill,
                        size: 16,
                        color: CalmBluePalette.glassStatusPending,
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            AppIcons.sparkleFill,
                            size: 15,
                            color: CalmBluePalette.glassStatusPending,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'Check-in',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: CalmBluePalette.glassHeaderInk,
                                fontSize: 12.2,
                                fontWeight: FontWeight.w600,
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
    );
  }
}
