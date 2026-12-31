import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../app/router.dart' show rootNavigatorKey;
import '../tour/feature_tour.dart';
import '../../core/providers/settings_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/motion/ascent_motion.dart';
import '../../shared/widgets/ascent_press_feedback.dart';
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

/// Every destination the You tab offers, grouped cleanly into **Ascent Suites**.
/// Medical tools live strictly in **Ascent Care**; food, fruits, juice and
/// water live in **Ascent Nourish**. It keeps every entry point the old More
/// tab and side drawer had (CLAUDE.md (workflow)); Backup, Phone access and the
/// tour live in Settings.
const youGroups = [
  YouGroup('Ascent Care · Medical', [
    YouEntry(
      icon: AppIcons.medication,
      tint: PillarTints.live,
      title: 'Care Plan',
      subtitle: 'Doses, plans and records',
      route: '/medicine',
    ),
    YouEntry(
      icon: AppIcons.favoriteOutline,
      tint: PillarTints.live,
      title: 'Health',
      subtitle: 'Steps, sleep and vitals',
      route: '/health',
    ),
  ]),
  YouGroup('Ascent Nourish · Daily fuel', [
    YouEntry(
      icon: AppIcons.eco,
      tint: PillarTints.grow,
      title: 'Nourish',
      subtitle: 'Fruits, juice and healthy habits',
      route: '/nourish',
    ),
    YouEntry(
      icon: AppIcons.waterDrop,
      tint: PillarTints.water,
      title: 'Water',
      subtitle: 'Daily goal and quick logs',
      route: '/hydration',
    ),
  ]),
  YouGroup('Ascent Day & Mind', [
    YouEntry(
      icon: AppIcons.psychology,
      tint: PillarTints.assistant,
      title: 'Buddy',
      subtitle: 'Plans with you and follows up',
      route: '/buddy',
    ),
    YouEntry(
      icon: AppIcons.eventNote,
      tint: PillarTints.plan,
      title: 'Plans',
      subtitle: 'Every plan, running and past',
      route: '/your-plans',
    ),
    YouEntry(
      icon: AppIcons.handshake,
      tint: PillarTints.promise,
      title: 'Promises',
      subtitle: 'Daily promises to yourself',
      route: '/promises',
    ),
    YouEntry(
      icon: AppIcons.menuBook,
      tint: PillarTints.grow,
      title: 'Library',
      subtitle: 'Notes, PDFs and Word files',
      route: '/library',
    ),
  ]),
  YouGroup('Ascent Focus, Money & Vault', [
    YouEntry(
      icon: AppIcons.timer,
      tint: PillarTints.plan,
      title: 'Focus',
      subtitle: 'Timed focus sessions',
      route: '/focus',
    ),
    YouEntry(
      icon: AppIcons.accountBalanceWallet,
      tint: PillarTints.money,
      title: 'Money',
      subtitle: 'Spending, bills and budgets',
      route: '/money',
    ),
    YouEntry(
      icon: AppIcons.luggage,
      tint: PillarTints.plan,
      title: 'Travel',
      subtitle: 'Trips, bookings and splits',
      route: '/travel',
    ),
    YouEntry(
      icon: AppIcons.shield,
      tint: PillarTints.money,
      title: 'Vault',
      subtitle: 'Cards, IDs and secure notes',
      route: '/vault',
    ),
    YouEntry(
      icon: AppIcons.insights,
      tint: PillarTints.plan,
      title: 'Your week',
      subtitle: 'This week next to last',
      route: '/week',
    ),
    YouEntry(
      icon: AppIcons.history,
      tint: PillarTints.neutral,
      title: 'History',
      subtitle: 'Search everything you did',
      route: '/history',
    ),
  ]),
];

/// Tools under the app grid.
const youTidy = YouEntry(
  icon: AppIcons.autoFixHigh,
  tint: PillarTints.plan,
  title: 'Tidy up',
  subtitle: 'Late piles, old reminders and names typed twice',
  route: '/tidy',
);

const youSettings = YouEntry(
  icon: AppIcons.settings,
  tint: PillarTints.neutral,
  title: 'Settings',
  subtitle: 'Profile, look, notifications, privacy and data',
  route: '/settings',
);

/// Put Ascent widgets on the phone's home screen.
const youWidgets = YouEntry(
  icon: AppIcons.dashboardCustomize,
  tint: PillarTints.plan,
  title: 'Home screen widgets',
  subtitle: 'Now, Today, Water and Capture',
  route: '/widgets',
);

/// The rows under the app grid.
const youTools = [youTidy, youWidgets, youSettings];

/// Starts the quick tour over Home ("Show me around").
void showMeAround(BuildContext context) {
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
}

/// The You tab: your profile, then every module as app icons in a few
/// groups (tap to open), then Settings (docs/PRODUCT.md §4).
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
          96 + bottom,
        ),
        children: [
          _Group(
            children: [
              _Row(
                entry: YouEntry(
                  icon: AppIcons.personOutline,
                  tint: PillarTints.plan,
                  title: name.isEmpty ? 'Your profile' : _titleCase(name),
                  subtitle: 'Name, birthday and assistant',
                  route: '/settings',
                ),
                leading: _Initial(name: name),
              ),
            ],
          ),
          for (final group in youGroups) ...[
            const SizedBox(height: AppSpace.s24),
            _GroupHeader(group.title),
            if (group.entries.length == 2)
              _SuitePairCard(entries: group.entries)
            else
              _AppGrid(entries: group.entries),
          ],
          const SizedBox(height: AppSpace.s28),
          _Group(children: [for (final e in youTools) _Row(entry: e)]),
        ],
      ),
    );
  }
}

/// Clean side-by-side suite card for 2-item flagship suites (**Ascent Care**,
/// **Ascent Nourish**) so there is zero empty whitespace. Stacks automatically
/// on narrow screens or large text scales (`> 1.35×`).
class _SuitePairCard extends StatelessWidget {
  const _SuitePairCard({required this.entries});
  final List<YouEntry> entries;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final stack =
          c.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(1) > 1.35;
      if (stack) {
        return _Group(children: [for (final e in entries) _Row(entry: e)]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpace.s10),
            Expanded(child: _SuiteMiniTile(entry: entries[i])),
          ],
        ],
      );
    },
  );
}

class _SuiteMiniTile extends StatelessWidget {
  const _SuiteMiniTile({required this.entry});
  final YouEntry entry;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = PillarTints.adapt(entry.tint, dark: dark);
    return AscentTonalCard(
      key: ValueKey('you_row_${entry.route}'),
      padding: EdgeInsets.zero,
      radius: 20,
      onTap: () {
        AscentHaptics.selectionClick();
        context.open(entry.route);
      },
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.s14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: dark ? .2 : .14),
                    borderRadius: AppGeometry.roundedr12,
                  ),
                  child: Icon(entry.icon, size: 22, color: c),
                ),
                const Spacer(),
                Icon(AppIcons.chevronRight, size: 18, color: g.inkMuted),
              ],
            ),
            const SizedBox(height: AppSpace.s10),
            Text(
              entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.listRowTitle.copyWith(
                color: g.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (entry.subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                entry.subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.caption.copyWith(
                  color: g.inkMuted,
                  height: 1.25,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A card of app icons, four to a row (three when narrow or text is big),
/// like a phone home screen.
class _AppGrid extends StatelessWidget {
  const _AppGrid({required this.entries});

  final List<YouEntry> entries;

  @override
  Widget build(BuildContext context) => AscentTonalCard(
    radius: 20,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.s8,
      vertical: AppSpace.s12,
    ),
    child: LayoutBuilder(
      builder: (context, c) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final cols = c.maxWidth < 300 || scale > 1.3 ? 3 : 4;
        final w = c.maxWidth / cols;
        return Wrap(
          runSpacing: AppSpace.s12,
          children: [
            for (final e in entries)
              SizedBox(
                width: w,
                child: _AppIcon(entry: e),
              ),
          ],
        );
      },
    ),
  );
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.entry});

  final YouEntry entry;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = PillarTints.adapt(entry.tint, dark: dark);
    return Semantics(
      button: true,
      label: entry.title,
      hint: entry.subtitle,
      excludeSemantics: true,
      child: AscentPressFeedback(
        child: InkWell(
          key: ValueKey('you_row_${entry.route}'),
          borderRadius: AppGeometry.roundedr12,
          onTap: () {
            AscentHaptics.selectionClick();
            context.open(entry.route);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s4,
              vertical: AppSpace.s4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: dark ? .2 : .14),
                    borderRadius: AppGeometry.roundedr16,
                  ),
                  child: Icon(entry.icon, size: 28, color: c),
                ),
                const SizedBox(height: AppSpace.s6),
                Text(
                  entry.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(color: g.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon tile edge (docs/DESIGN_SYSTEM.md §3.3: 30 px tiles in grouped lists).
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
          AscentHaptics.selectionClick();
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
