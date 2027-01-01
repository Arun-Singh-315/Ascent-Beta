import 'package:flutter/material.dart';

import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/icons/app_icons.dart';
import '../../money/money_activity.dart' show categoryIcon;
import 'home_header_feed.dart';

class HeaderSectionSpec {
  const HeaderSectionSpec({
    required this.keyName,
    required this.icon,
    required this.title,
    required this.accent,
    required this.fill,
    required this.rimColor,
    required this.items,
    required this.allIds,
    this.badgeText,
    this.showFeatureTags = false,
    this.onHeaderTap,
    this.moreCount = 0,
    this.onMore,
  });

  final String keyName;
  final IconData icon;
  final String title;
  final String? badgeText;
  final Color accent;
  final Color fill;
  final Color rimColor;
  final List<HeaderFeedItem> items;
  final List<String> allIds;
  final bool showFeatureTags;
  final VoidCallback? onHeaderTap;
  final int moreCount;
  final VoidCallback? onMore;
}

/// Two categorized cards side-by-side (50/50 split) separated by a crisp 1px
/// vertical divider so the Home header stays short vertically.
class PairedSectionCard extends StatelessWidget {
  const PairedSectionCard({
    super.key,
    required this.left,
    required this.right,
    required this.rimColor,
    required this.onTapItem,
    required this.onDismissItem,
    required this.onDismissSection,
  });

  final HeaderSectionSpec left;
  final HeaderSectionSpec right;
  final Color rimColor;
  final ValueChanged<HeaderFeedItem> onTapItem;
  final ValueChanged<String> onDismissItem;
  final ValueChanged<List<String>> onDismissSection;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderPanelFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: rimColor.withValues(alpha: 0.72), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ColoredBox(
                color: left.fill == CalmBluePalette.glassHeaderPanelFill
                    ? Colors.transparent
                    : left.fill,
                child: _SectionColumn(
                  key: ValueKey(left.keyName),
                  spec: left,
                  compact: true,
                  onTapItem: onTapItem,
                  onDismissItem: onDismissItem,
                  onDismissSection: () => onDismissSection(left.allIds),
                ),
              ),
            ),
            Container(
              width: 1,
              color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.9),
            ),
            Expanded(
              child: ColoredBox(
                color: right.fill == CalmBluePalette.glassHeaderPanelFill
                    ? Colors.transparent
                    : right.fill,
                child: _SectionColumn(
                  key: ValueKey(right.keyName),
                  spec: right,
                  compact: true,
                  onTapItem: onTapItem,
                  onDismissItem: onDismissItem,
                  onDismissSection: () => onDismissSection(right.allIds),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HeaderSectionCard extends StatelessWidget {
  const HeaderSectionCard({
    super.key,
    required this.spec,
    required this.compact,
    required this.onTapItem,
    required this.onDismissItem,
    required this.onDismissSection,
  });

  final HeaderSectionSpec spec;
  final bool compact;
  final ValueChanged<HeaderFeedItem> onTapItem;
  final ValueChanged<String> onDismissItem;
  final VoidCallback onDismissSection;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: spec.fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: spec.rimColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: _SectionColumn(
        spec: spec,
        compact: compact,
        onTapItem: onTapItem,
        onDismissItem: onDismissItem,
        onDismissSection: onDismissSection,
      ),
    );
  }
}

class _SectionColumn extends StatelessWidget {
  const _SectionColumn({
    super.key,
    required this.spec,
    required this.compact,
    required this.onTapItem,
    required this.onDismissItem,
    required this.onDismissSection,
  });

  final HeaderSectionSpec spec;
  final bool compact;
  final ValueChanged<HeaderFeedItem> onTapItem;
  final ValueChanged<String> onDismissItem;
  final VoidCallback onDismissSection;

  @override
  Widget build(BuildContext context) {
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 10 : 13,
            compact ? 8 : 9,
            compact ? 6 : 8,
            compact ? 6 : 7,
          ),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: spec.onHeaderTap,
                  child: Row(
                    children: [
                      Icon(
                        spec.icon,
                        size: compact ? 12 : 13.5,
                        color: spec.accent,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          spec.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: muted,
                            fontSize: compact ? 9.6 : 10.2,
                            letterSpacing: 0.75,
                          ),
                        ),
                      ),
                      if (spec.badgeText != null) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: spec.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            spec.badgeText!,
                            style: AscentTextStyles.meta.copyWith(
                              color: spec.accent,
                              fontSize: 9.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      if (!compact && spec.onHeaderTap != null) ...[
                        const Spacer(),
                        Text(
                          'Open ›',
                          style: AscentTextStyles.meta.copyWith(
                            color: soft,
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                key: ValueKey('home_header_clear_${spec.keyName}'),
                borderRadius: BorderRadius.circular(999),
                onTap: onDismissSection,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(AppIcons.close, size: 13, color: muted),
                ),
              ),
            ],
          ),
        ),
        for (final item in spec.items) ...[
          Container(
            height: 1,
            color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.65),
          ),
          Dismissible(
            key: ValueKey('dismiss_${item.id}'),
            direction: DismissDirection.horizontal,
            onDismissed: (_) => onDismissItem(item.id),
            child: compact
                ? _CompactHalfRow(
                    key: ValueKey('home_header_item_${item.id}'),
                    item: item,
                    showFeatureTag: spec.showFeatureTags,
                    rimColor: spec.rimColor,
                    onTap: () => onTapItem(item),
                  )
                : _HeaderFeedRow(
                    key: ValueKey('home_header_item_${item.id}'),
                    item: item,
                    showFeatureTag: spec.showFeatureTags,
                    rimColor: spec.rimColor,
                    onTap: () => onTapItem(item),
                  ),
          ),
        ],
        if (spec.moreCount > 0 && spec.onMore != null) ...[
          Container(
            height: 1,
            color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.5),
          ),
          InkWell(
            onTap: spec.onMore,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 13,
                vertical: compact ? 6 : 7,
              ),
              child: Text(
                compact
                    ? '+${spec.moreCount} more ›'
                    : 'Show ${spec.moreCount} more ›',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: CalmBluePalette.glassStatusLive,
                  fontSize: compact ? 10.6 : 11.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Ultra-compact row designed for 50/50 split half-width cards: title + amount
/// on top, subtitle + tiny pill underneath so titles never truncate to 4 chars.
class _CompactHalfRow extends StatelessWidget {
  const _CompactHalfRow({
    super.key,
    required this.item,
    required this.showFeatureTag,
    required this.rimColor,
    required this.onTap,
  });

  final HeaderFeedItem item;
  final bool showFeatureTag;
  final Color rimColor;
  final VoidCallback onTap;

  Color _toneColor() => switch (item.tone) {
    HeaderItemTone.urgent => CalmBluePalette.glassStatusUrgent,
    HeaderItemTone.pending => CalmBluePalette.glassStatusPending,
    HeaderItemTone.live => CalmBluePalette.glassStatusLive,
    HeaderItemTone.positive => CalmBluePalette.glassStatusReady,
    HeaderItemTone.mind => CalmBluePalette.glassStatusMind,
    HeaderItemTone.neutral => CalmBluePalette.glassHeaderInkSoft,
  };

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final tint = _toneColor();
    final sub = showFeatureTag
        ? '${item.featureTag} · ${item.subtitle}'
        : item.subtitle;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 9, 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: tint,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: ink,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                ),
                if (item.trailingText != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    item.trailingText!,
                    maxLines: 1,
                    style: AscentTextStyles.tabular(AscentTextStyles.meta)
                        .copyWith(
                          color: item.tone == HeaderItemTone.positive
                              ? CalmBluePalette.glassStatusReady
                              : ink,
                          fontSize: 11.4,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: soft,
                      fontSize: 10.3,
                      height: 1.1,
                    ),
                  ),
                ),
                if (item.trailingText == null && item.actionLabel != null) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: item.tone == HeaderItemTone.urgent
                          ? CalmBluePalette.glassStatusUrgent.withValues(
                              alpha: 0.18,
                            )
                          : CalmBluePalette.glassHeaderTileActive,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: item.tone == HeaderItemTone.urgent
                            ? CalmBluePalette.glassStatusUrgent.withValues(
                                alpha: 0.45,
                              )
                            : rimColor.withValues(alpha: 0.5),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      item.actionLabel!,
                      maxLines: 1,
                      style: AscentTextStyles.meta.copyWith(
                        color: item.tone == HeaderItemTone.urgent
                            ? CalmBluePalette.glassStatusUrgent
                            : ink,
                        fontSize: 9.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderFeedRow extends StatelessWidget {
  const _HeaderFeedRow({
    super.key,
    required this.item,
    required this.showFeatureTag,
    required this.rimColor,
    required this.onTap,
  });

  final HeaderFeedItem item;
  final bool showFeatureTag;
  final Color rimColor;
  final VoidCallback onTap;

  Color _toneColor() => switch (item.tone) {
    HeaderItemTone.urgent => CalmBluePalette.glassStatusUrgent,
    HeaderItemTone.pending => CalmBluePalette.glassStatusPending,
    HeaderItemTone.live => CalmBluePalette.glassStatusLive,
    HeaderItemTone.positive => CalmBluePalette.glassStatusReady,
    HeaderItemTone.mind => CalmBluePalette.glassStatusMind,
    HeaderItemTone.neutral => CalmBluePalette.glassHeaderInkSoft,
  };

  IconData _leadingIcon() {
    if (item.txCategory != null) return categoryIcon(item.txCategory!);
    return switch (item.actionKind) {
      HeaderActionKind.openFocus => AppIcons.timer,
      HeaderActionKind.takeDose ||
      HeaderActionKind.openCareMedicine => AppIcons.medication,
      HeaderActionKind.addWater => AppIcons.waterDrop,
      HeaderActionKind.openReminders => AppIcons.alarm,
      HeaderActionKind.openMoneyBills => AppIcons.repeat,
      HeaderActionKind.openMoneyReview ||
      HeaderActionKind.openMoneyVerify ||
      HeaderActionKind.openMoneyDispute => AppIcons.errorOutline,
      HeaderActionKind.openMoneySort => AppIcons.receiptLong,
      HeaderActionKind.openMoney ||
      HeaderActionKind.openPayment => AppIcons.accountBalanceWallet,
      HeaderActionKind.openThought => AppIcons.lightbulbOutline,
      HeaderActionKind.openPromises => AppIcons.autoAwesome,
      HeaderActionKind.openThings || HeaderActionKind.openTask =>
        item.tone == HeaderItemTone.positive
            ? AppIcons.checkCircleOutline
            : AppIcons.checklist,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final tint = _toneColor();
    final sub = showFeatureTag
        ? '${item.featureTag} · ${item.subtitle}'
        : item.subtitle;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 11, 7),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(_leadingIcon(), size: 14.5, color: tint),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.18,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: soft,
                        fontSize: 11.1,
                        height: 1.12,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.trailingText != null) ...[
                const SizedBox(width: 8),
                Text(
                  item.trailingText!,
                  maxLines: 1,
                  style: AscentTextStyles.tabular(AscentTextStyles.meta)
                      .copyWith(
                        color: item.tone == HeaderItemTone.positive
                            ? CalmBluePalette.glassStatusReady
                            : ink,
                        fontSize: 12.4,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ] else if (item.actionLabel != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: item.tone == HeaderItemTone.urgent
                        ? CalmBluePalette.glassStatusUrgent.withValues(
                            alpha: 0.18,
                          )
                        : CalmBluePalette.glassHeaderTileActive,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: item.tone == HeaderItemTone.urgent
                          ? CalmBluePalette.glassStatusUrgent.withValues(
                              alpha: 0.5,
                            )
                          : rimColor.withValues(alpha: 0.6),
                      width: 0.9,
                    ),
                  ),
                  child: Text(
                    item.actionLabel!,
                    maxLines: 1,
                    style: AscentTextStyles.meta.copyWith(
                      color: item.tone == HeaderItemTone.urgent
                          ? CalmBluePalette.glassStatusUrgent
                          : ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
