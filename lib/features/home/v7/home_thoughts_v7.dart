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
import '../../../core/utils/rich_note_sanitizer.dart';
import '../../../shared/widgets/ascent_composer.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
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
    final text = sanitizeRichNote(raw);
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

/// Framed mini-window preview of recent thoughts (newest first) with zero
/// nested scrolling: shows 1 full spacious note when the latest note is big,
/// or 2 crisp compact notes when short — preserving real line breaks & bullets.
class _ChatList extends StatelessWidget {
  const _ChatList({required this.chat});
  final List<ChatEntry> chat;

  bool _isBig(ChatEntry e) {
    final txt = e.text.trim();
    return txt.length > 110 || txt.split('\n').length >= 3;
  }

  @override
  Widget build(BuildContext context) {
    final latest = chat.reversed.toList();
    final firstIsBig = _isBig(latest.first);
    final shown = firstIsBig
        ? latest.take(1).toList()
        : latest.take(2).toList();
    return Column(
      key: const ValueKey('home_thoughts_list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _CompactThoughtRow(
            key: ValueKey('home_thought_${shown[i].thought.id}'),
            entry: shown[i],
            spacious: firstIsBig,
          ),
        ],
      ],
    );
  }
}

/// One framed thought preview window. Hold to throw to To-do / Reminder /
/// Pin / Archive. Tap to open directly in Mindspace.
class _CompactThoughtRow extends ConsumerWidget {
  const _CompactThoughtRow({
    super.key,
    required this.entry,
    this.spacious = false,
  });
  final ChatEntry entry;
  final bool spacious;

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final th = entry.thought;
    final cleanText = entry.text.trim();
    final maxLines = spacious ? 6 : 3;
    final lines = cleanText.split('\n');
    final probablyCut =
        lines.length > maxLines || cleanText.length > (spacious ? 240 : 110);
    return AscentThrowable(
      title: cleanText.split('\n').first,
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
      child: Material(
        color: Theme.of(context).brightness == Brightness.dark
            ? Colors.transparent
            : t.recessed.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.open('/thought-wall?thought=${th.id}'),
          child: Container(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white.withValues(alpha: 0.22)
                    : t.separator,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  label: 'Thought: ${entry.text}',
                  child: ThoughtRichText(
                    cleanText,
                    maxLines: maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.thought.copyWith(
                      color: t.label,
                      fontSize: spacious ? 14.5 : 14,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (th.isPinned) ...[
                      Icon(AppIcons.pin, size: 12, color: t.think),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      _timeLabel(th.createdAt),
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                        fontSize: 11.2,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      probablyCut ? 'Read more ›' : 'Open ›',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
