import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../app/router.dart' show rootNavigatorKey;
import '../tour/feature_tour.dart';
import '../../core/providers/settings_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/ascent_scaffold.dart';

/// One row in the You list.
class YouEntry {
  const YouEntry({
    required this.icon,
    required this.tint,
    required this.title,
    required this.route,
    this.subtitle,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String? subtitle;
  final String route;
}

/// A titled group of [YouEntry] rows.
class YouGroup {
  const YouGroup(this.title, this.entries);

  final String title;
  final List<YouEntry> entries;
}

/// Every destination the You tab offers. It keeps every entry point the old
/// More tab and side drawer had (CLAUDE.md §9).
const youGroups = [
  YouGroup('Daily rhythm', [
    YouEntry(
      icon: AppIcons.waterDrop,
      tint: PillarTints.water,
      title: 'Water',
      subtitle: 'Daily goal and quick logs',
      route: '/hydration',
    ),
    YouEntry(
      icon: AppIcons.medication,
      tint: PillarTints.live,
      title: 'Medicines',
      subtitle: 'Doses, care plans and reports',
      route: '/medicine',
    ),
    YouEntry(
      icon: AppIcons.accountBalanceWallet,
      tint: PillarTints.money,
      title: 'Money',
      subtitle: 'Spending, bills and budgets',
      route: '/money',
    ),
    YouEntry(
      icon: AppIcons.timer,
      tint: PillarTints.plan,
      title: 'Focus',
      subtitle: 'Focus sessions',
      route: '/focus',
    ),
  ]),
  YouGroup('Plan', [
    YouEntry(
      icon: AppIcons.handshake,
      tint: PillarTints.promise,
      title: 'Promises',
      subtitle: 'Daily promises to yourself',
      route: '/promises',
    ),
    YouEntry(
      icon: AppIcons.luggage,
      tint: PillarTints.plan,
      title: 'Travel',
      subtitle: 'Trips, places, bills and photos',
      route: '/travel',
    ),
    YouEntry(
      icon: AppIcons.menuBook,
      tint: PillarTints.grow,
      title: 'Library',
      subtitle: 'Notes, PDFs and Word files, with progress',
      route: '/library',
    ),
  ]),
  YouGroup('Private', [
    YouEntry(
      icon: AppIcons.shield,
      tint: PillarTints.money,
      title: 'Vault',
      subtitle: 'Cards, IDs and secure notes',
      route: '/vault',
    ),
    YouEntry(
      icon: AppIcons.history,
      tint: PillarTints.neutral,
      title: 'History',
      subtitle: 'Search everything you did',
      route: '/history',
    ),
    YouEntry(
      icon: AppIcons.favoriteOutline,
      tint: PillarTints.live,
      title: 'Health Connect',
      subtitle: 'Steps and sleep in, water out',
      route: '/health',
    ),
    YouEntry(
      icon: AppIcons.insights,
      tint: PillarTints.plan,
      title: 'Your week',
      subtitle: 'This week next to the last one',
      route: '/week',
    ),
    YouEntry(
      icon: AppIcons.autoFixHigh,
      tint: PillarTints.plan,
      title: 'Tidy up',
      subtitle: 'Late piles, old reminders and names typed twice',
      route: '/tidy',
    ),
    YouEntry(
      icon: AppIcons.backup,
      tint: PillarTints.plan,
      title: 'Backup & restore',
      subtitle: 'Keep a copy of everything safe',
      route: '/backup',
    ),
    YouEntry(
      icon: AppIcons.autoAwesome,
      tint: PillarTints.plan,
      title: 'Show me around',
      subtitle: 'A quick tour of what is where',
      route: youTourRoute,
    ),
    YouEntry(
      icon: AppIcons.shield,
      tint: PillarTints.plan,
      title: 'Phone access',
      subtitle: 'Notifications, location, SMS and more',
      route: '/phone-access',
    ),
    YouEntry(
      icon: AppIcons.settings,
      tint: PillarTints.neutral,
      title: 'Settings',
      subtitle: 'Theme, notifications and preferences',
      route: '/settings',
    ),
  ]),
];

/// The You tab: profile, Life and Grow modules, Vault, Analytics, History and
/// Settings as an inset grouped list (CLAUDE.md §4).
class YouScreen extends ConsumerWidget {
  const YouScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(userProfileStreamProvider).value?.name.trim() ?? '';
    final bottom = MediaQuery.paddingOf(context).bottom;
    return AscentScaffold(
      title: 'You',
      largeTitle: true,
      showBackButton: false,
      showFeatureHelp: false,
      backgroundColor: context.glass.bg,
      body: ListView(
        key: const ValueKey('you_list'),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          AppSpace.s24 + bottom,
        ),
        children: [
          _Group(
            children: [
              _Row(
                entry: YouEntry(
                  icon: AppIcons.personOutline,
                  tint: PillarTints.plan,
                  title: name.isEmpty ? 'Your profile' : _titleCase(name),
                  subtitle: 'Name, theme and preferences',
                  route: '/settings',
                ),
                leading: _Initial(name: name),
              ),
            ],
          ),
          for (final group in youGroups) ...[
            const SizedBox(height: AppSpace.s28),
            _GroupHeader(group.title),
            _Group(
              children: [for (final entry in group.entries) _Row(entry: entry)],
            ),
          ],
        ],
      ),
    );
  }
}

/// Icon tile edge (CLAUDE.md §3.3: 30 px tiles in grouped lists).
const _tileSize = 34.0;

String _titleCase(String value) => value
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.s16,
      AppSpace.s0,
      AppSpace.s16,
      AppSpace.s8,
    ),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: AscentTextStyles.caption.copyWith(color: context.glass.inkMuted),
      ),
    ),
  );
}

/// A rounded inset group with hairlines inset past the icon tile.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return ClipRRect(
      borderRadius: AppGeometry.roundedr12,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.only(
                    left: AppSpace.s16 + _tileSize + AppSpace.s12,
                  ),
                  child: Divider(height: 1, thickness: 1, color: g.line),
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, this.leading});

  final YouEntry entry;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final subtitle = entry.subtitle;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('you_row_${entry.route}'),
        onTap: () {
          HapticFeedback.selectionClick();
          if (entry.route == youTourRoute) {
            // Back to Home, then the tour over it.
            context.go('/home');
            Future<void>.delayed(const Duration(milliseconds: 500), () {
              final root = rootNavigatorKey.currentContext;
              if (root == null || !root.mounted) return;
              startFeatureTour(
                root,
                steps: ascentTourSteps(
                  ProviderScope.containerOf(root).read(assistantNameProvider),
                ),
              );
            });
            return;
          }
          context.open(entry.route);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s16,
              vertical: AppSpace.s10,
            ),
            child: Row(
              children: [
                leading ?? _IconTile(icon: entry.icon, tint: entry.tint),
                const SizedBox(width: AppSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.title,
                        style: AscentTextStyles.listRowTitle.copyWith(
                          color: g.ink,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: AscentTextStyles.supportingText.copyWith(
                            color: g.inkMuted,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.s8),
                Icon(AppIcons.chevronRight, size: 20, color: g.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, required this.tint});

  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = PillarTints.adapt(tint, dark: dark);
    return Container(
      width: _tileSize,
      height: _tileSize,
      decoration: BoxDecoration(
        color: c.withValues(alpha: dark ? .18 : .14),
        borderRadius: AppGeometry.roundedr8,
      ),
      child: Icon(icon, size: 18, color: c),
    );
  }
}

class _Initial extends StatelessWidget {
  const _Initial({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = PillarTints.adapt(
      PillarTints.plan,
      dark: Theme.of(context).brightness == Brightness.dark,
    );
    return Container(
      width: _tileSize,
      height: _tileSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: .16),
        shape: BoxShape.circle,
      ),
      child: name.isEmpty
          ? Icon(AppIcons.personOutline, size: 18, color: c)
          : Text(
              name[0].toUpperCase(),
              style: AscentTextStyles.listRowTitle.copyWith(color: c),
            ),
    );
  }
}
