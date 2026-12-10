import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/home_layout_provider.dart';
import '../../../core/services/haptics.dart';
import '../model/evening_wrap.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/undo_snackbar.dart';

enum _SectionAction { up, down, hide, customize }

/// Long-press anywhere on a Home card that isn't itself long-pressable
/// (a row, a thought) to move it, hide it or open Your Home, the way a
/// phone's home screen works.
class HomeSectionMenu extends ConsumerWidget {
  const HomeSectionMenu({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    AscentHaptics.mediumImpact();
    final layout = ref.read(homeLayoutProvider);
    // The wrap-up is empty before 9 pm, so moves step over it then.
    final skip = isWrapUpTime(DateTime.now()) ? <String>{} : {'wrapup'};
    final shown = layout.shown.where((s) => !skip.contains(s)).toList();
    final at = shown.indexOf(id);
    final name = homeSections[id]!;
    final picked = await showAscentActionMenu<_SectionAction>(
      context: context,
      title: name,
      actions: [
        if (at > 0)
          const AscentAction(
            _SectionAction.up,
            'Move up',
            AppIcons.arrowUpward,
          ),
        if (at >= 0 && at < shown.length - 1)
          const AscentAction(
            _SectionAction.down,
            'Move down',
            AppIcons.arrowDownward,
          ),
        const AscentAction(
          _SectionAction.hide,
          'Hide from Home',
          AppIcons.visibilityOff,
        ),
        const AscentAction(
          _SectionAction.customize,
          'Customize Home',
          AppIcons.dashboardCustomize,
        ),
      ],
    );
    if (picked == null || !context.mounted) return;
    final notifier = ref.read(homeLayoutProvider.notifier);
    switch (picked) {
      case _SectionAction.up:
        await notifier.save(layout.move(id, -1, skip: skip));
      case _SectionAction.down:
        await notifier.save(layout.move(id, 1, skip: skip));
      case _SectionAction.hide:
        await notifier.save(layout.show(id, false));
        if (context.mounted) {
          showUndoSnackbar(
            context,
            message: '$name hidden. Bring it back from Customize Home.',
            onUndo: () => notifier.save(layout),
          );
        }
      case _SectionAction.customize:
        context.push('/home-layout');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    customSemanticsActions: {
      CustomSemanticsAction(label: 'Arrange ${homeSections[id]}'): () =>
          _open(context, ref),
    },
    child: GestureDetector(
      key: ValueKey('home_section_menu_$id'),
      behavior: HitTestBehavior.deferToChild,
      onLongPress: () => _open(context, ref),
      child: child,
    ),
  );
}
