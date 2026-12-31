import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/travel/trip_purpose.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_card.dart';

/// Shared icon mapping for every [TripPurpose].
IconData purposeIcon(TripPurpose p) => switch (p) {
  TripPurpose.vacation => AppIcons.mapPin,
  TripPurpose.wedding => AppIcons.favorite,
  TripPurpose.work => AppIcons.badge,
  TripPurpose.family => AppIcons.home,
  TripPurpose.pilgrimage => AppIcons.star,
  TripPurpose.medical => AppIcons.medicalServices,
  TripPurpose.roadTrip => AppIcons.taxi,
  TripPurpose.event => AppIcons.ticket,
  TripPurpose.custom => AppIcons.checklist,
};

/// Shared icon mapping for [TripAttachmentCategory].
IconData attachmentCategoryIcon(TripAttachmentCategory c) => switch (c) {
  TripAttachmentCategory.ticket => AppIcons.ticket,
  TripAttachmentCategory.stay => AppIcons.hotel,
  TripAttachmentCategory.invite => AppIcons.favorite,
  TripAttachmentCategory.identity => AppIcons.badge,
  TripAttachmentCategory.health => AppIcons.medicalServices,
  TripAttachmentCategory.receipt => AppIcons.receiptLong,
  TripAttachmentCategory.qrPass => AppIcons.directionsSubway,
  TripAttachmentCategory.note => AppIcons.notes,
  TripAttachmentCategory.other => AppIcons.attachFile,
};

/// Standard calm scaffold used across all Travel 3.0 focused screens.
class TravelV3Scaffold extends StatelessWidget {
  const TravelV3Scaffold({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    required this.children,
    this.actions = const [],
    this.footer,
    this.floatingActionButton,
    this.onBack,
  });

  final String eyebrow;
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final Widget? footer;
  final Widget? floatingActionButton;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.canvas,
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s8,
                AppSpace.s8,
                AppSpace.s12,
                AppSpace.s4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                    icon: Icon(AppIcons.arrowBack, color: t.label),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                  ),
                  const Spacer(),
                  ...actions,
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s4,
                  AppSpace.s16,
                  AppSpace.s32,
                ),
                children: [
                  Text(
                    eyebrow.toUpperCase(),
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.action,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s4),
                  Text(
                    title,
                    style: AscentTextStyles.greeting.copyWith(
                      color: t.label,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s4),
                    Text(
                      subtitle!,
                      style: AscentTextStyles.bodyMedium.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpace.s16),
                  ...children,
                ],
              ),
            ),
            if (footer != null)
              Container(
                decoration: BoxDecoration(
                  color: t.surface,
                  border: Border(top: BorderSide(color: t.separator)),
                ),
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s12,
                  AppSpace.s16,
                  AppSpace.s12,
                ),
                child: footer!,
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact pill badge reading purely from theme tokens.
class TravelV3Pill extends StatelessWidget {
  const TravelV3Pill({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.background,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = color ?? t.action;
    final bg = background ?? t.actionTint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppGeometry.roundedr99,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean navigable module card for the Travel 3.0 dashboard.
class TravelV3ModuleCard extends StatelessWidget {
  const TravelV3ModuleCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    this.locked = false,
    this.muted = false,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final bool locked;
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: muted ? t.recessed : t.actionTint,
              borderRadius: AppGeometry.roundedr12,
            ),
            child: Icon(
              icon,
              size: 21,
              color: muted ? t.labelSecondary : t.action,
            ),
          ),
          const SizedBox(width: AppSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: AscentTextStyles.label.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (locked) ...[
                      const SizedBox(width: 6),
                      Icon(AppIcons.lock, size: 14, color: t.labelSecondary),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AscentTextStyles.supportingText.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (badge != null && badge!.isNotEmpty) ...[
            const SizedBox(width: AppSpace.s8),
            TravelV3Pill(
              label: badge!,
              color: muted ? t.labelSecondary : t.action,
              background: muted ? t.recessed : t.actionTint,
            ),
          ],
          const SizedBox(width: 4),
          Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
        ],
      ),
    );
  }
}

/// Consistent section heading inside Travel 3.0 lists.
class TravelV3SectionHeader extends StatelessWidget {
  const TravelV3SectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s16, bottom: AppSpace.s8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: AscentTextStyles.eyebrow.copyWith(
                color: t.labelSecondary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
