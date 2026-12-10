import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/home_layout_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_switch.dart';
import '../../shared/widgets/undo_snackbar.dart';

/// Your Home: show, hide and drag Home's cards into the order you want.
/// Changes apply at once; the header and Now always stay on top.
class HomeLayoutScreen extends ConsumerWidget {
  const HomeLayoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(homeLayoutProvider);
    final notifier = ref.read(homeLayoutProvider.notifier);
    final t = context.tokens;
    final isDefault =
        layout.toJson().toString() == HomeLayout.defaults().toJson().toString();

    return AscentScaffold(
      title: 'Your Home',
      showFeatureHelp: false,
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s20,
              AppSpace.s8,
              AppSpace.s20,
              AppSpace.s16,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Drag to reorder. Your greeting and Now always stay at the '
                'top. Hiding a card never deletes anything in it.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.s16),
            sliver: SliverReorderableList(
              itemCount: layout.order.length,
              onReorderStart: (_) => AscentHaptics.selectionClick(),
              onReorderItem: (from, to) {
                final next = [...layout.order];
                next.insert(to, next.removeAt(from));
                AscentHaptics.lightImpact();
                notifier.save(layout.copyWith(order: next));
              },
              proxyDecorator: (child, _, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, child) => Transform.scale(
                  scale: 1 + .03 * Curves.easeOut.transform(animation.value),
                  child: Material(
                    color: Colors.transparent,
                    elevation: 8 * animation.value,
                    shadowColor: CalmBluePalette.cardShadow,
                    borderRadius: AppGeometry.roundedr12,
                    child: child,
                  ),
                ),
                child: child,
              ),
              itemBuilder: (context, i) {
                final id = layout.order[i];
                return _SectionRow(
                  key: ValueKey('home_layout_$id'),
                  index: i,
                  id: id,
                  first: i == 0,
                  last: i == layout.order.length - 1,
                  shown: layout.visible.contains(id),
                  onShow: (on) {
                    AscentHaptics.selectionClick();
                    notifier.save(layout.show(id, on));
                  },
                );
              },
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s24),
              child: isDefault
                  ? const SizedBox.shrink()
                  : Center(
                      child: AscentButton.ghost(
                        key: const ValueKey('home_layout_reset'),
                        label: 'Back to the standard Home',
                        icon: AppIcons.restartAlt,
                        onPressed: () {
                          final before = layout;
                          notifier.save(HomeLayout.defaults());
                          showUndoSnackbar(
                            context,
                            message: 'Standard Home restored',
                            onUndo: () => notifier.save(before),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One card of Home in the list: a handle, its name and what it shows,
/// and a switch. Rows share one rounded group with hairlines between them.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.index,
    required this.id,
    required this.first,
    required this.last,
    required this.shown,
    required this.onShow,
  });

  final int index;
  final String id;
  final bool first, last, shown;
  final ValueChanged<bool> onShow;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final name = homeSections[id]!;
    final radius = BorderRadius.vertical(
      top: first ? AppGeometry.radiusr12 : Radius.zero,
      bottom: last ? AppGeometry.radiusr12 : Radius.zero,
    );
    return ReorderableDelayedDragStartListener(
      index: index,
      child: DecoratedBox(
        decoration: BoxDecoration(color: t.surface, borderRadius: radius),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s4,
                AppSpace.s8,
                AppSpace.s12,
                AppSpace.s8,
              ),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: Tooltip(
                      message: 'Drag to move $name',
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          AppIcons.dragIndicator,
                          size: 20,
                          color: t.labelTertiary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: shown ? 1 : .55,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                          Text(
                            homeSectionHints[id]!,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                  Semantics(
                    label: 'Show $name on Home',
                    child: AscentSwitch(
                      key: ValueKey('home_layout_switch_$id'),
                      value: shown,
                      onChanged: onShow,
                    ),
                  ),
                ],
              ),
            ),
            if (!last)
              Divider(
                height: 1,
                thickness: 1,
                indent: 48,
                color: t.separator.withValues(alpha: .7),
              ),
          ],
        ),
      ),
    );
  }
}
