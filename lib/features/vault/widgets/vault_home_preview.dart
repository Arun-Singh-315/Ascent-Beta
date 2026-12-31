import '../../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/glass_theme.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/glass_surface.dart';
import '../../home/v7/home_dark_glass.dart';
import '../models/vault_item_model.dart';
import '../providers/vault_providers.dart';

class VaultHomePreview extends ConsumerWidget {
  const VaultHomePreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final isUnlocked = ref.watch(vaultSessionUnlockedProvider);
    final count = ref.watch(vaultItemCountProvider);
    final items = ref.watch(vaultItemsStreamProvider).value ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── SECTION HEADING (Strict Rule 18 Adherence) ─────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              'Vault',
              style: AscentTextStyles.homeTitle.copyWith(
                color: g.ink,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextButton.icon(
              onPressed: () {
                AscentHaptics.selectionClick();
                context.push('/vault');
              },
              icon: Icon(
                isUnlocked ? AppIcons.lockOpen : AppIcons.shield,
                size: 16,
                color: g.clay,
              ),
              label: Text(
                isUnlocked ? 'Open' : 'Unlock',
                style: TextStyle(color: g.clay, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),

        const SizedBox(height: AppSpace.s12),

        // ── UNIFIED GLASS SURFACE ─────────────────────────────────────
        if (g.isDark)
          HomeDarkGlassCard(
            key: const ValueKey('home_vault_card'),
            radius: 18,
            padding: const EdgeInsets.all(AppSpace.s16),
            onTap: () {
              AscentHaptics.selectionClick();
              context.push('/vault');
            },
            child: isUnlocked
                ? _buildUnlockedContent(context, g, count, items)
                : _buildLockedContent(context, g, count),
          )
        else
          GlassSurface(
            key: const ValueKey('home_vault_card'),
            borderRadius: BorderRadius.circular(18),
            padding: const EdgeInsets.all(AppSpace.s16),
            enableBlur: true,
            onTap: () {
              AscentHaptics.selectionClick();
              context.push('/vault');
            },
            child: isUnlocked
                ? _buildUnlockedContent(context, g, count, items)
                : _buildLockedContent(context, g, count),
          ),
      ],
    );
  }

  Widget _buildLockedContent(BuildContext context, AscentGlass g, int count) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: g.clay.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(AppIcons.shield, color: g.clay, size: 24),
          ),
          const SizedBox(height: AppSpace.s12),
          Text(
            'Encrypted & Locked',
            textAlign: TextAlign.center,
            style: AscentTextStyles.displaySmall.copyWith(
              color: g.ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            count > 0
                ? '$count secure item(s) protected'
                : 'Cards, IDs, logins & docs',
            textAlign: TextAlign.center,
            style: AscentTextStyles.caption.copyWith(color: g.inkMuted),
          ),
          const SizedBox(height: AppSpace.s12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: g.isDark
                  ? Colors.white.withValues(alpha: 0.09)
                  : g.fill.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: g.isDark
                    ? Colors.white.withValues(alpha: 0.24)
                    : g.line,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.fingerprint, size: 16, color: g.clay),
                const SizedBox(width: 5),
                Text(
                  'Unlock',
                  style: TextStyle(
                    color: g.clay,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnlockedContent(
    BuildContext context,
    AscentGlass g,
    int count,
    List<VaultItem> items,
  ) {
    final cardCount = items
        .where((i) => i.category == VaultCategory.card)
        .length;
    final idCount = items
        .where((i) => i.category == VaultCategory.idDoc)
        .length;
    final loginCount = items
        .where((i) => i.category == VaultCategory.login)
        .length;
    final otherCount = count - (cardCount + idCount + loginCount);

    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: g.sage.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(AppIcons.lockOpen, color: g.sage, size: 22),
          ),
          const SizedBox(height: AppSpace.s10),
          Text(
            'Vault Unlocked',
            textAlign: TextAlign.center,
            style: AscentTextStyles.displaySmall.copyWith(
              color: g.ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '$count items accessible in secure session',
            textAlign: TextAlign.center,
            style: AscentTextStyles.caption.copyWith(color: g.inkMuted),
          ),
          if (count > 0) ...[
            const SizedBox(height: AppSpace.s12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                if (cardCount > 0)
                  _buildBadge(g, AppIcons.creditCard, '$cardCount Cards'),
                if (idCount > 0) _buildBadge(g, AppIcons.badge, '$idCount IDs'),
                if (loginCount > 0)
                  _buildBadge(g, AppIcons.key, '$loginCount Logins'),
                if (otherCount > 0)
                  _buildBadge(g, AppIcons.folder, '$otherCount Files'),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBadge(AscentGlass g, IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: g.isDark
            ? Colors.white.withValues(alpha: 0.09)
            : g.fill.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: g.isDark
              ? Colors.white.withValues(alpha: 0.22)
              : g.line.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: g.clay),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              color: g.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
