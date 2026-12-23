import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/buddy_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/buddy/buddy_answer.dart';
import '../../../core/buddy/buddy_invite.dart';
import '../../../core/buddy/buddy_phone_session.dart';
import '../../../core/buddy/buddy_plans.dart';
import '../../../core/buddy/day_state.dart';
import '../../../core/database/app_database.dart';
import '../../buddy/day_check.dart';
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
import '../../../shared/widgets/panel_origin.dart';
import '../../buddy/buddy_look.dart';
import '../../buddy/buddy_pulse_card.dart';
import '../../buddy/buddy_quick_add.dart';
import '../../buddy/plan_pad_screen.dart';
import '../../buddy/your_plans_screen.dart';
import '../../../app/app_navigation.dart';
import 'home_region.dart';

/// Buddy on Home: one line about the day, what matters right now, a way to
/// start (or go back to) a plan, and a field to tell Buddy something ("call
/// mom at 6") that is added at once. Nothing unfolds here: a tap on any part
/// opens the screen it is about.
class HomeBuddySection extends ConsumerStatefulWidget {
  const HomeBuddySection({super.key});

  /// Opens Buddy from [context]'s card, sending [prompt] when given.
  static void open(BuildContext context, {String? prompt}) {
    AscentHaptics.lightImpact();
    // Plans are written on the plan pad.
    if (prompt != null && buddyPlanAsk.hasMatch(prompt)) {
      return openPlanPad(context, prompt);
    }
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
  DayStateRow? rest,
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
      openPlanPad(card, text);
      return;
    }
    if (feelingIn(text) case final kind?) {
      _text.clear();
      final row = await takeDayOff(context, kind, tell: false);
      if (!mounted) return;
      setState(
        () => _reply = (
          text: restTitle(
            kind,
            ref.read(userProfileStreamProvider).value?.name ?? '',
          ),
          detail: restDetail(kind, row.movedTasks.length),
          route: null,
          receipt: null,
          rest: row,
        ),
      );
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
          rest: null,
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
          rest: null,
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
            rest: null,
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
            rest: null,
          ),
        );
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _undoReply() async {
    final receipt = _reply?.receipt, rest = _reply?.rest;
    if (receipt == null && rest == null) return;
    AscentHaptics.selectionClick();
    if (receipt != null) await buddyQuickUndo(ref, receipt);
    if (rest != null) await ref.read(dayStatesProvider).remove(rest);
    ref.invalidate(buddyPulseProvider);
    if (mounted) {
      setState(
        () => _reply = (
          text: 'Undone',
          detail: rest == null ? 'Nothing was added.' : 'Your day is back.',
          route: null,
          receipt: null,
          rest: null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localHourProvider);
    final name = ref.watch(assistantNameProvider);
    final pulse = ref.watch(buddyPulseProvider).value;
    final session = ref.watch(buddyPhoneSessionProvider);
    final invite = pulse == null ? null : buddyInvite(pulse);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final live = ref.watch(buddyNowPlanProvider);
    final record = ref.watch(planRecordProvider).value;
    final day = ref.watch(dayPictureProvider).value;
    final resting = day?.resting ?? false;
    final slip = day?.slip(DateTime.now());
    final allFacts = pulse == null
        ? const <BuddyFact>[]
        : buddyFacts(
            pulse,
            planLine: live == null
                ? null
                : '${live.title} · ${live.done} of ${live.total} done',
            planDetail: live == null || live.finished
                ? null
                : planNowLine(live, DateTime.now()),
            planRoute: live == null ? null : planRoute(live.id),
            record: record?.lines ?? const [],
          );
    // On a rest day only looking after yourself is worth a mention.
    final facts = [
      for (final f in allFacts)
        if (!resting || f.kind == FactKind.dose || f.kind == FactKind.water) f,
    ];
    return HomeRegion(
      key: const ValueKey('home_buddy'),
      child: Builder(
        builder: (card) => ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final draft = ref.watch(planDraftProvider) != null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  name: name,
                  line: resting
                      ? 'Rest. I’ve got your plan; it can wait.'
                      : slip != null
                      ? 'Not your usual day? Tell me and I’ll adjust.'
                      : draft
                      ? 'Your plan is waiting. Pick up where you left it.'
                      : invite?.ask ?? 'Want to plan your day together?',
                  onTap: () => HomeBuddySection.open(card),
                ),
                if (draft) ...[
                  const SizedBox(height: 10),
                  AscentButton.tonal(
                    key: const ValueKey('home_buddy_continue'),
                    compact: true,
                    expanded: true,
                    icon: AppIcons.arrowForward,
                    label: 'Continue your plan',
                    onPressed: () => openPlanPad(card),
                  ),
                ],
                if (!draft && facts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  BuddyTicker(facts: facts),
                ],
                // The question's answers, one tap from a plan.
                if (!draft && !resting && slip == null) ...[
                  const SizedBox(height: 12),
                  _Starts(
                    card: card,
                    starts:
                        invite?.starts ??
                        const [('Plan my day', 'Plan my day')],
                  ),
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
                          onUndo:
                              _reply!.receipt == null && _reply!.rest == null
                              ? null
                              : _undoReply,
                          onOpen: _reply!.route == null
                              ? null
                              : () {
                                  AscentHaptics.selectionClick();
                                  context.open(_reply!.route!);
                                },
                          onClose: () {
                            AscentHaptics.selectionClick();
                            setState(() => _reply = null);
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Buddy's mark, its name and one line; tap to open Buddy.
class _Header extends StatelessWidget {
  const _Header({required this.name, required this.line, required this.onTap});
  final String name;
  final String line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: '$name. $line',
      excludeSemantics: true,
      child: AscentPressFeedback(
        child: GestureDetector(
          key: const ValueKey('home_buddy_open'),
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
                Icon(AppIcons.chevronRight, size: 20, color: t.labelTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ways to start planning, as chips that open Buddy already asked.
class _Starts extends StatelessWidget {
  const _Starts({required this.card, required this.starts});
  final BuildContext card;
  final List<(String, String)> starts;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (label, prompt) in starts)
        AscentButton.outlined(
          key: ValueKey('home_buddy_start_$label'),
          compact: true,
          label: label,
          onPressed: () => HomeBuddySection.open(card, prompt: prompt),
        ),
    ],
  );
}

/// Buddy's live ticker: a small screen inside the card that turns through
/// what matters right now (a plan under way, what slipped, what's next,
/// free time, water, how your plans have been going). Tap to open what it
/// Static, high-signal briefing card: top 1–2 actionable facts without
/// auto-rotation. Each row opens the screen it is about.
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
    if (facts.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final shown = facts.take(2).toList();
    return Container(
      key: const ValueKey('home_buddy_ticker'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.recessed.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'SUMMARY',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Divider(height: 1, thickness: 1, color: t.separator),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => context.open(shown[i].route),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      look(t, shown[i].kind).$1,
                      size: 16,
                      color: look(t, shown[i].kind).$2,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shown[i].text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (shown[i].detail case final detail?)
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      AppIcons.chevronRight,
                      size: 16,
                      color: t.labelTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ],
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
