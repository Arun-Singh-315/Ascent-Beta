import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_throwable.dart';
import '../../thought_wall/board/board_actions.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/widgets/thought_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../shared/widgets/ascent_composer.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../thought_wall/board/thought_lines.dart';
import '../../thought_wall/thought_quick_add.dart';
import '../model/thought_chat.dart';
import 'home_empty.dart';
import 'home_airy.dart';
import 'home_region.dart';

final thoughtLinkedTasksProvider = StreamProvider.autoDispose
    .family<List<Task>, String>((ref, ids) {
      return ref.watch(thoughtDaoProvider).watchTasksFromThoughts(_ids(ids));
    });

final thoughtLinkedRemindersProvider = StreamProvider.autoDispose
    .family<List<(int, Reminder)>, String>((ref, ids) {
      return ref.watch(thoughtDaoProvider).watchRemindersForThoughts(_ids(ids));
    });

List<int> _ids(String key) => [
  for (final s in key.split(','))
    if (s.isNotEmpty) int.parse(s),
];

/// The thoughts Home's chat shows: the latest 20 (it scrolls inside its
/// section, so more history costs no page height).
final homeChatThoughtsProvider = StreamProvider.autoDispose<List<Thought>>((
  ref,
) {
  return ref.watch(thoughtDaoProvider).watchRecentThoughts(limit: 20);
});

final homeThoughtChatProvider = Provider.autoDispose<List<ChatEntry>>((ref) {
  final thoughts = ref.watch(homeChatThoughtsProvider).value ?? const [];
  final key = [for (final t in thoughts) t.id].join(',');
  return buildThoughtChat(
    thoughts,
    tasks: ref.watch(thoughtLinkedTasksProvider(key)).value ?? const [],
    reminders: ref.watch(thoughtLinkedRemindersProvider(key)).value ?? const [],
    now: DateTime.now(),
    max: 20,
  );
});

/// Home v7 Thoughts: a short conversation and a field to add one.
class HomeThoughtsSection extends ConsumerStatefulWidget {
  const HomeThoughtsSection({super.key});

  @override
  ConsumerState<HomeThoughtsSection> createState() =>
      _HomeThoughtsSectionState();
}

class _HomeThoughtsSectionState extends ConsumerState<HomeThoughtsSection> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    final dao = ref.read(thoughtDaoProvider);
    try {
      final id = await dao.insertThought(
        ThoughtTableCompanion.insert(content: text),
      );
      if (!mounted) return;
      AscentHaptics.lightImpact();
      _text.clear();
      AscentSnackBar.show(
        context,
        message: 'Thought saved',
        actionLabel: 'Undo',
        onAction: () => dao.deleteThought(id),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not save. Your text is still here.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.mind)) {
      return const SizedBox.shrink();
    }
    final chat = ref.watch(homeThoughtChatProvider);
    return HomeRegion(
      key: const ValueKey('home_mind_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.mind,
            title: 'Thoughts',
            tint: homeMindTint(context),
            trailing: AscentSmallButton.ghost(
              label: 'All',
              semanticLabel: 'Open all thoughts',
              onPressed: () => context.open('/thought-wall'),
            ),
          ),
          const SizedBox(height: 4),
          if (chat.isEmpty)
            HomeEmpty(
              key: const ValueKey('home_mind_empty'),
              glyph: AscentGlyph.mind,
              color: homeMindTint(context),
              title: 'Clear your head',
              message:
                  'Ideas, notes, lists: write anything below. '
                  'It’s kept safe in Mind.',
            )
          else
            _ChatList(chat: chat),
          const SizedBox(height: 10),
          AscentComposer(
            key: const ValueKey('home_mind_composer'),
            controller: _text,
            focusNode: _focus,
            hint: 'What’s on your mind?',
            maxLines: 4,
            formatting: true,
            busy: _saving,
            fieldKey: const ValueKey('home_mind_field'),
            sendKey: const ValueKey('home_mind_send'),
            sendTooltip: 'Save thought',
            onSend: _save,
          ),
        ],
      ),
    );
  }
}

/// Compact 2-line preview of the latest 4 thoughts, newest first, with no
/// nested scroll container. Tap any row to open it directly in Mindspace.
class _ChatList extends StatelessWidget {
  const _ChatList({required this.chat});
  final List<ChatEntry> chat;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // chat arrives oldest-first from buildThoughtChat; show latest 4 newest-first.
    final latest = chat.reversed.take(4).toList();
    return Column(
      key: const ValueKey('home_thoughts_list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < latest.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: t.separator),
          _CompactThoughtRow(
            key: ValueKey('home_thought_${latest[i].thought.id}'),
            entry: latest[i],
          ),
        ],
      ],
    );
  }
}

/// One compact hairline-separated thought row: up to 2 lines of readable text
/// with a quiet time label on the right. Hold to throw to To-do / Reminder /
/// Pin / Archive.
class _CompactThoughtRow extends ConsumerWidget {
  const _CompactThoughtRow({super.key, required this.entry});
  final ChatEntry entry;

  Future<void> _togglePin(BuildContext context, WidgetRef ref) async {
    final th = entry.thought;
    final dao = ref.read(thoughtDaoProvider);
    await dao.togglePin(th.id);
    if (!context.mounted) return;
    AscentSnackBar.show(
      context,
      message: th.isPinned ? 'Unpinned' : 'Pinned',
      actionLabel: 'Undo',
      onAction: () => dao.togglePin(th.id),
    );
  }

  String _timeLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return DateFormat('h:mm a').format(dt).toLowerCase();
    if (diff == 1) return 'Yest';
    if (diff < 7) return DateFormat('EEE').format(dt);
    return DateFormat('d MMM').format(dt);
  }

  String _summaryText(String raw) {
    final lines = parseThoughtLines(raw);
    if (!lines.any((l) => l.isItem)) return raw.trim();
    final parts = lines
        .take(3)
        .map((l) => l.isCheckbox ? '${l.isDone ? "☑" : "☐"} ${l.text}' : l.text)
        .join(', ');
    final extra = lines.length > 3 ? ' +${lines.length - 3}' : '';
    return '$parts$extra';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final th = entry.thought;
    final summary = _summaryText(entry.text);
    return AscentThrowable(
      title: entry.text.trim().split('\n').first,
      targets: [
        ThrowTarget(
          id: 'todo',
          label: 'To-do',
          icon: AppIcons.addTask,
          color: t.action,
          onThrow: () => convertThoughtWithQuickAdd(context, ref, th),
        ),
        ThrowTarget(
          id: 'remind',
          label: 'Remind me',
          icon: AppIcons.notificationsActive,
          color: t.warning,
          onThrow: () =>
              convertThoughtWithQuickAdd(context, ref, th, remind: true),
        ),
        ThrowTarget(
          id: 'pin',
          label: th.isPinned ? 'Unpin' : 'Pin',
          icon: AppIcons.pin,
          color: t.think,
          onThrow: () => _togglePin(context, ref),
        ),
        ThrowTarget(
          id: 'archive',
          label: 'Archive',
          icon: AppIcons.archive,
          color: t.labelSecondary,
          onThrow: () => archiveThoughtsWithUndo(context, ref, [th]),
        ),
      ],
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.open('/thought-wall?thought=${th.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  label: 'Thought: ${entry.text}',
                  child: ThoughtRichText(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.thought.copyWith(
                      color: t.label,
                      fontSize: 13.5,
                      height: 1.32,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (th.isPinned) ...[
                      Icon(AppIcons.pin, size: 12, color: t.think),
                      const SizedBox(width: 3),
                    ],
                    Text(
                      _timeLabel(th.createdAt),
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
