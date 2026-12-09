import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/buddy_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/buddy/buddy_answer.dart';
import '../../../core/buddy/buddy_invite.dart';
import '../../../core/buddy/buddy_phone_session.dart';
import '../../../core/buddy/buddy_plan.dart';
import '../../../core/buddy/buddy_plans.dart';
import '../../../core/buddy/buddy_pulse.dart';
import '../../../core/buddy/plan_record.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/local_day_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/services/quick_capture_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_composer.dart';
import '../../../shared/widgets/ascent_press_feedback.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/live_rotator.dart';
import '../../../shared/widgets/panel_origin.dart';
import '../../buddy/buddy_look.dart';
import '../../buddy/buddy_pulse_card.dart';
import '../../buddy/buddy_quick_add.dart';
import 'home_region.dart';

/// Whether Buddy's Home card is open. Small by default; remembered while the
/// app runs.
final homeBuddyOpenProvider = NotifierProvider<_OpenNotifier, bool>(
  _OpenNotifier.new,
);

class _OpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void toggle() => state = !state;
}

/// Buddy on Home. Small, it is one line about the day and, when you were
/// shaping a plan, a way back to it. Tap it and it opens up right here: the
/// question, ways to start planning, the next few things to tick off, and a
/// field to tell Buddy something ("call mom at 6") that is added at once.
class HomeBuddySection extends ConsumerStatefulWidget {
  const HomeBuddySection({super.key});

  /// Opens Buddy from [context]'s card, sending [prompt] when given.
  static void open(BuildContext context, {String? prompt}) {
    AscentHaptics.lightImpact();
    final origin = panelOriginOf(context);
    context.push(
      Uri(
        path: '/buddy',
        queryParameters: prompt == null ? null : {'prompt': prompt},
      ).toString(),
      extra: origin,
    );
  }

  @override
  ConsumerState<HomeBuddySection> createState() => _HomeBuddySectionState();
}

/// Buddy's reply inside the card: an answer, or what was just added.
typedef _CardReply = ({
  String text,
  String? detail,
  String? route,
  CaptureReceipt? receipt,
});

class _HomeBuddySectionState extends ConsumerState<HomeBuddySection> {
  final _text = TextEditingController();
  bool _saving = false;

  /// The last reply, shown under the field until the next one or a close.
  _CardReply? _reply;

  /// What sending the typed text will do.
  String? _preview;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTyping);
  }

  void _onTyping() {
    final next = buddyQuickPreview(
      ref,
      _text.text,
      ref.read(assistantNameProvider),
    );
    if (next != _preview && mounted) setState(() => _preview = next);
  }

  /// Ticked here, hidden at once while the pulse reloads.
  final _ticked = <int>{};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _tell(BuildContext card, String said) async {
    final text = said.trim();
    if (text.isEmpty || _saving) return;
    if (buddyPlanAsk.hasMatch(text)) {
      _text.clear();
      HomeBuddySection.open(card, prompt: text);
      return;
    }
    AscentHaptics.lightImpact();
    if (isBuddyQuestion(text)) {
      setState(() => _saving = true);
      final pulse = await ref.read(buddyPulseProvider.future);
      if (!mounted) return;
      final answer = buddyAnswer(pulse, text);
      setState(() => _saving = false);
      if (answer == null) {
        // Not about today: Buddy takes it from here.
        _text.clear();
        if (card.mounted) HomeBuddySection.open(card, prompt: text);
        return;
      }
      _text.clear();
      setState(
        () => _reply = (
          text: answer.text,
          detail: answer.detail,
          route: answer.route,
          receipt: null,
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final preview = _preview;
      final receipt = await buddyQuickAdd(ref, text);
      _text.clear();
      ref.invalidate(buddyPulseProvider);
      if (!mounted) return;
      final first = receipt.items.isEmpty ? null : receipt.items.first;
      setState(
        () => _reply = (
          text: receipt.items.length == 1
              ? 'Added “${first!.title}”'
              : 'Added ${receipt.items.length} things',
          detail: receipt.items.length == 1
              ? preview?.replaceFirst(RegExp(r'^Adds '), '') ??
                    first!.destination
              : receipt.items.map((i) => i.title).take(3).join(', '),
          route: first?.route,
          receipt: receipt,
        ),
      );
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(
          () => _reply = (
            text: 'Not added yet',
            detail: '${e.message}',
            route: null,
            receipt: null,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _reply = (
            text: 'Couldn’t add that',
            detail: 'Nothing changed. Try again in a moment.',
            route: null,
            receipt: null,
          ),
        );
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _undoReply() async {
    final receipt = _reply?.receipt;
    if (receipt == null) return;
    AscentHaptics.selectionClick();
    await buddyQuickUndo(ref, receipt);
    ref.invalidate(buddyPulseProvider);
    if (mounted) {
      setState(
        () => _reply = (
          text: 'Undone',
          detail: 'Nothing was added.',
          route: null,
          receipt: null,
        ),
      );
    }
  }

  Future<void> _tick(PulseTask task) async {
    AscentHaptics.lightImpact();
    setState(() => _ticked.add(task.id));
    final dao = ref.read(databaseProvider).taskDao;
    final undo = await dao.completeWithUndo(task.id);
    if (!mounted) return;
    if (undo == null) {
      setState(() => _ticked.remove(task.id));
      AscentSnackBar.show(context, message: 'Open it in Things to finish it.');
      return;
    }
    ref.invalidate(buddyPulseProvider);
    AscentSnackBar.undo(
      context,
      message: '“${task.title}” done',
      onUndo: () async {
        await dao.undoCompletion(undo);
        if (mounted) setState(() => _ticked.remove(task.id));
        ref.invalidate(buddyPulseProvider);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localHourProvider);
    final name = ref.watch(assistantNameProvider);
    final pulse = ref.watch(buddyPulseProvider).value;
    final open = ref.watch(homeBuddyOpenProvider);
    final session = ref.watch(buddyPhoneSessionProvider);
    final invite = pulse == null ? null : buddyInvite(pulse);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final next =
        [
          for (final p in pulse?.today ?? const <PulseTask>[])
            if (!p.done && !_ticked.contains(p.id)) p,
        ]..sort(
          (a, b) => (a.at ?? DateTime(9999)).compareTo(b.at ?? DateTime(9999)),
        );
    final live = ref.watch(buddyNowPlanProvider);
    final record = ref.watch(planRecordProvider).value;
    final facts = pulse == null
        ? const <BuddyFact>[]
        : buddyFacts(
            pulse,
            planLine: live == null
                ? null
                : '${live.title} · ${live.done} of ${live.total} done',
            planDetail: live?.current == null
                ? null
                : 'Now: ${live!.current!.title}',
            record: record?.lines ?? const [],
          );
    return HomeRegion(
      key: const ValueKey('home_buddy'),
      child: Builder(
        builder: (card) => ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final draft = session.openPlan;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  name: name,
                  line: draft != null
                      ? 'Your plan is waiting · ${planSummary(draft)}'
                      : invite?.ask ?? 'Want to plan your day together?',
                  open: open,
                  onTap: () {
                    AscentHaptics.selectionClick();
                    ref.read(homeBuddyOpenProvider.notifier).toggle();
                  },
                ),
                if (draft != null && !open) ...[
                  const SizedBox(height: 10),
                  AscentButton.tonal(
                    key: const ValueKey('home_buddy_continue'),
                    compact: true,
                    expanded: true,
                    icon: AppIcons.arrowForward,
                    label: 'Continue your plan',
                    onPressed: () => HomeBuddySection.open(card),
                  ),
                ],
                if (draft == null && facts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  BuddyTicker(facts: facts),
                ],
                const SizedBox(height: 14),
                // One place on Home to say anything: added at once ("call
                // mom at 6", "spent 250 on lunch") or, to plan, Buddy opens.
                AscentComposer(
                  key: const ValueKey('home_buddy_composer'),
                  controller: _text,
                  hint: 'Ask or add anything',
                  busy: _saving,
                  minHeight: 60,
                  submitOnEnter: true,
                  edge: BuddyPalette.mark,
                  leading: const Padding(
                    padding: EdgeInsets.fromLTRB(10, 10, 4, 10),
                    child: BuddyMark(size: 28),
                  ),
                  fieldKey: const ValueKey('home_buddy_field'),
                  sendKey: const ValueKey('home_buddy_send'),
                  sendTooltip: 'Send to $name',
                  onSend: (s) => _tell(card, s),
                ),
                AnimatedSize(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _preview == null || _text.text.trim().isEmpty
                      ? const SizedBox(width: double.infinity)
                      : _Preview(text: _preview!),
                ),
                AnimatedSwitcher(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SizeTransition(
                      sizeFactor: a,
                      alignment: Alignment.topCenter,
                      child: child,
                    ),
                  ),
                  child: _reply == null
                      ? const SizedBox(width: double.infinity)
                      : _ReplyCard(
                          key: ValueKey(_reply),
                          name: name,
                          reply: _reply!,
                          onUndo: _reply!.receipt == null ? null : _undoReply,
                          onOpen: _reply!.route == null
                              ? null
                              : () {
                                  AscentHaptics.selectionClick();
                                  context.push(_reply!.route!);
                                },
                          onClose: () {
                            AscentHaptics.selectionClick();
                            setState(() => _reply = null);
                          },
                        ),
                ),
                AnimatedSize(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: open
                      ? _Body(
                          card: card,
                          starts:
                              invite?.starts ??
                              const [('Plan my day', 'Plan my day')],
                          draft: draft,
                          next: next.take(3).toList(),
                          name: name,
                          onTick: _tick,
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Buddy's mark, its name and one line; tap to open or close the card.
class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.line,
    required this.open,
    required this.onTap,
  });
  final String name;
  final String line;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      expanded: open,
      label: '$name. $line',
      excludeSemantics: true,
      child: AscentPressFeedback(
        child: GestureDetector(
          key: const ValueKey('home_buddy_toggle'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                const BuddyMark(size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                      Text(
                        line,
                        key: const ValueKey('home_buddy_line'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: t.separator),
                    ),
                    child: Icon(
                      AppIcons.expandMore,
                      size: 20,
                      color: t.labelSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The open card: ask, starts, next things to tick off, and a field.
class _Body extends StatelessWidget {
  const _Body({
    required this.card,
    required this.starts,
    required this.draft,
    required this.next,
    required this.name,
    required this.onTick,
  });
  final BuildContext card;
  final List<(String, String)> starts;
  final Map<String, dynamic>? draft;
  final List<PulseTask> next;
  final String name;
  final ValueChanged<PulseTask> onTick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const ValueKey('home_buddy_body'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draft != null)
            AscentButton.primary(
              key: const ValueKey('home_buddy_continue'),
              compact: true,
              expanded: true,
              icon: AppIcons.arrowForward,
              label: 'Continue your plan',
              onPressed: () => HomeBuddySection.open(card),
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, (label, prompt)) in starts.indexed)
                  i == 0
                      ? AscentButton.primary(
                          key: ValueKey('home_buddy_start_$label'),
                          compact: true,
                          icon: AppIcons.autoAwesome,
                          label: label,
                          onPressed: () =>
                              HomeBuddySection.open(card, prompt: prompt),
                        )
                      : AscentButton.outlined(
                          key: ValueKey('home_buddy_start_$label'),
                          compact: true,
                          label: label,
                          onPressed: () =>
                              HomeBuddySection.open(card, prompt: prompt),
                        ),
              ],
            ),
          ],
          if (next.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'NEXT UP',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 6),
            for (final task in next) _TickRow(task: task, onTick: onTick),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.ghost(
              key: const ValueKey('home_buddy_open'),
              compact: true,
              icon: AppIcons.arrowForward,
              iconAtEnd: true,
              label: 'Open $name',
              onPressed: () => HomeBuddySection.open(card),
            ),
          ),
        ],
      ),
    );
  }
}

/// One open thing with a circle to tick it off right here.
class _TickRow extends StatelessWidget {
  const _TickRow({required this.task, required this.onTick});
  final PulseTask task;
  final ValueChanged<PulseTask> onTick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final at = task.at;
    final when = at == null
        ? 'Any time'
        : planTimeLabel('${at.hour}:${at.minute.toString().padLeft(2, '0')}');
    return Semantics(
      button: true,
      label: 'Mark ${task.title} done',
      excludeSemantics: true,
      child: AscentPressFeedback(
        child: GestureDetector(
          key: ValueKey('home_buddy_tick_${task.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onTick(task),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: t.labelTertiary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  when,
                  style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Buddy's live ticker: a small screen inside the card that turns through
/// what matters right now (a plan under way, what slipped, what's next,
/// free time, water, how your plans have been going). Tap to flip.
class BuddyTicker extends StatelessWidget {
  const BuddyTicker({super.key, required this.facts});
  final List<BuddyFact> facts;

  static (IconData, Color) look(AscentTokens t, FactKind k) => switch (k) {
    FactKind.plan => (AppIcons.timeline, t.action),
    FactKind.slipped => (AppIcons.eventRepeat, t.warning),
    FactKind.dose => (AppIcons.medication, t.care),
    FactKind.next => (AppIcons.schedule, t.action),
    FactKind.done => (AppIcons.checkCircle, t.success),
    FactKind.free => (AppIcons.eventAvailable, t.think),
    FactKind.water => (AppIcons.waterDrop, t.water),
    FactKind.record => (AppIcons.localFireDepartment, t.warning),
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      key: const ValueKey('home_buddy_ticker'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.recessed.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'RIGHT NOW',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 6),
          LiveRotator(
            children: [
              for (final f in facts)
                LiveFact(
                  icon: look(t, f.kind).$1,
                  tint: look(t, f.kind).$2,
                  text: f.text,
                  detail: f.detail,
                  style: AscentTextStyles.label.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w500,
                  ),
                  detailStyle: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What sending will do, under the field while typing.
class _Preview extends StatelessWidget {
  const _Preview({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const ValueKey('home_buddy_preview'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(AppIcons.arrowForward, size: 14, color: t.action),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Buddy's reply in the card: an answer about the day or what was added,
/// with Undo and Open when they apply.
class _ReplyCard extends StatelessWidget {
  const _ReplyCard({
    super.key,
    required this.name,
    required this.reply,
    required this.onClose,
    this.onUndo,
    this.onOpen,
  });
  final String name;
  final _CardReply reply;
  final VoidCallback onClose;
  final VoidCallback? onUndo, onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        key: const ValueKey('home_buddy_reply'),
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
        decoration: BoxDecoration(
          color: t.recessed.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: BuddyMark(size: 24),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          reply.text,
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (reply.detail != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            reply.detail!,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                AscentButton.icon(
                  key: const ValueKey('home_buddy_reply_close'),
                  icon: AppIcons.close,
                  compact: true,
                  tooltip: 'Close $name’s reply',
                  onPressed: onClose,
                ),
              ],
            ),
            if (onUndo != null || onOpen != null)
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Wrap(
                  spacing: 4,
                  children: [
                    if (onUndo != null)
                      AscentButton.ghost(
                        key: const ValueKey('home_buddy_reply_undo'),
                        compact: true,
                        icon: AppIcons.undo,
                        label: 'Undo',
                        onPressed: onUndo,
                      ),
                    if (onOpen != null)
                      AscentButton.ghost(
                        key: const ValueKey('home_buddy_reply_open'),
                        compact: true,
                        icon: AppIcons.arrowForward,
                        iconAtEnd: true,
                        label: 'Open',
                        onPressed: onOpen,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
