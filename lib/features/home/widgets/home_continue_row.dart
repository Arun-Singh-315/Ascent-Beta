import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/media/media_history.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/grouped_list.dart';

/// "Continue · Tum Hi Ho · Spotify": what you played last (within 12 h),
/// one tap back into its app, playing again when it can. Hold to forget.
class HomeContinueRow extends ConsumerWidget {
  const HomeContinueRow({super.key, this.clock});

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final items = ref.watch(recentMediaProvider).value ?? const [];
    final item = continueItem(items, clock ?? DateTime.now());
    if (item == null) return const SizedBox.shrink();
    final who = item.artist.isEmpty
        ? item.source
        : '${item.artist} · ${item.source}';
    Future<void> open() async {
      AscentHaptics.lightImpact();
      final media = ref.read(mediaHistoryProvider);
      final played = await media.resume(item.package);
      final opened = await ref.read(openAppsProvider).launch(item.package);
      if (!played && !opened && context.mounted) {
        AscentSnackBar.show(context, message: 'Couldn’t open ${item.source}');
      }
    }

    Future<void> menu() async {
      final pick = await showAscentActionMenu<String>(
        context: context,
        title: item.title,
        actions: const [
          AscentAction(
            'forget',
            'Forget what I played',
            AppIcons.deleteOutline,
            destructive: true,
          ),
        ],
      );
      if (pick != 'forget') return;
      await ref.read(mediaHistoryProvider).forget();
      ref.invalidate(recentMediaProvider);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        onLongPress: menu,
        child: GroupedList(
          key: const ValueKey('home_continue'),
          rows: [
            GroupedRow(
              leading: GroupedRow.tile(
                context,
                AppIcons.playCircleOutline,
                color: t.action,
              ),
              title: 'Continue · ${item.title}',
              subtitle: who,
              trailing: Icon(AppIcons.playArrow, size: 22, color: t.action),
              onTap: open,
            ),
          ],
        ),
      ),
    );
  }
}
