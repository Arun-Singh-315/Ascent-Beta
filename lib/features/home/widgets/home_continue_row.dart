import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/media/media_history.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../v7/home_region.dart';

/// "Back to it" (the user's call, Dec 2026): what you were playing, in its
/// own labelled box on Home. The newest gets a full card (title, who, app,
/// when, and one Play that opens its app and resumes it); up to two
/// earlier ones sit under it as quiet lines. Only plays from the last
/// 12 h; hold the card to forget them all.
class HomeContinueRow extends ConsumerWidget {
  const HomeContinueRow({super.key, this.clock});

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(recentMediaProvider).value ?? const [];
    final now = clock ?? DateTime.now();
    final recent = continueItems(items, now);
    if (recent.isEmpty) return const SizedBox.shrink();

    Future<void> open(MediaItem item) async {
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
        title: 'What you played',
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

    final first = recent.first;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: HomeGroup(
        key: const ValueKey('home_continue'),
        icon: AppIcons.headphones,
        title: 'Back to it',
        child: GestureDetector(
          onLongPress: menu,
          child: HomeRegion(
            tight: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Latest(
                  item: first,
                  ago: playedAgo(first.at, now),
                  onPlay: () => open(first),
                ),
                for (final item in recent.skip(1)) ...[
                  Divider(height: 20, color: context.tokens.separator),
                  _Earlier(
                    item: item,
                    ago: playedAgo(item.at, now),
                    onTap: () => open(item),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The newest play: a tinted play tile, the title large, who and which
/// app under it, when it played, and Play.
class _Latest extends StatelessWidget {
  const _Latest({required this.item, required this.ago, required this.onPlay});
  final MediaItem item;
  final String ago;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final who = [
      if (item.artist.isNotEmpty) item.artist,
      if (item.source.isNotEmpty) item.source,
    ].join(' · ');
    return Semantics(
      button: true,
      label: 'Continue ${item.title}${who.isEmpty ? '' : ', $who'}, $ago',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('home_continue_latest'),
        borderRadius: BorderRadius.circular(12),
        onTap: onPlay,
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: t.actionTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(AppIcons.playArrow, size: 26, color: t.action),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                  if (who.isNotEmpty)
                    Text(
                      who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  Text(
                    ago,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AscentSmallButton.filled(
              key: const ValueKey('home_continue_play'),
              label: 'Play',
              semanticLabel: 'Play ${item.title}',
              onPressed: onPlay,
            ),
          ],
        ),
      ),
    );
  }
}

/// An earlier play: one quiet line, a tap opens it.
class _Earlier extends StatelessWidget {
  const _Earlier({required this.item, required this.ago, required this.onTap});
  final MediaItem item;
  final String ago;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: 'Open ${item.title} in ${item.source}, $ago',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Icon(
                AppIcons.playCircleOutline,
                size: 20,
                color: t.labelSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: item.title,
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                      if (item.source.isNotEmpty)
                        TextSpan(
                          text: ' · ${item.source}',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                ago,
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
