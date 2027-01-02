import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/buddy_palette.dart';
import '../../app/theme/text_styles.dart';
import '../../core/ai/riya_hub_intents.dart';
import '../../core/buddy/buddy_agent.dart';
import '../../core/buddy/buddy_key.dart';
import '../../core/buddy/buddy_tools.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/claude_client.dart';
import '../../app/router.dart' show AscentRoutes;
import 'package:go_router/go_router.dart';
import '../../core/buddy/buddy_answer.dart';
import '../../core/buddy/buddy_phone_session.dart';
import '../../core/buddy/day_state.dart';
import 'day_check.dart';
import '../../core/buddy/plan_record.dart';
import '../../core/providers/database_provider.dart';
import '../../core/travel/booking_providers.dart';
import '../../core/travel/travel_providers.dart';
import '../travel/booking/booking_answer.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_composer.dart';
import '../../shared/widgets/ascent_pinned_footer.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import 'package:intl/intl.dart';

import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/voice_mic_button.dart';
import '../planning/widgets/buddy_inline_plan_card.dart';
import 'buddy_look.dart';
import 'buddy_plan_views.dart';
import 'plan_pad_screen.dart';
import 'your_plans_screen.dart';
import 'buddy_pulse_card.dart';
import 'buddy_quick_add.dart';

/// Your buddy: an AI (with your own key) that reads your Ascent data, plans
/// with you and remembers what matters. Plans arrive as cards you Apply;
/// nothing changes until you tap.
class BuddyScreen extends ConsumerStatefulWidget {
  const BuddyScreen({super.key, this.prompt});

  /// Sent as soon as the buddy is ready (e.g. "Plan my day").
  final String? prompt;

  @override
  ConsumerState<BuddyScreen> createState() => _BuddyScreenState();
}

class _BuddyScreenState extends ConsumerState<BuddyScreen>
    with ComposerVoiceMixin {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  BuddyError? _error;
  bool _sentInitial = false;

  /// The on-phone conversation (no key, or offline). It lives outside this
  /// screen, so going back or switching tabs keeps what was said.
  late final BuddyPhoneSession _session = ref.read(buddyPhoneSessionProvider);
  RiyaHubIntents? _hubIntents;

  RiyaHubIntents get _hub =>
      _hubIntents ??= RiyaHubIntents(ref.read(databaseProvider));

  /// No key: show the key form instead of on-phone planning.
  bool _showConnect = false;
  String? _inlinePlanRequest;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  });

  Future<void> _send(BuddyConversation c, String text) async {
    if (text.trim().isEmpty || _busy) return;
    // Plans are written on the plan pad, not in the chat.
    if (buddyPlanAsk.hasMatch(text)) {
      _input.clear();
      return _startLocal(text);
    }
    // "Down with fever" clears the day first, then Buddy answers.
    if (feelingIn(text) case final kind?) {
      await takeDayOff(context, kind);
      if (!mounted) return;
    }
    AscentHaptics.lightImpact();
    _input.clear();
    setState(() {
      _busy = true;
      _error = null;
    });
    _toEnd();
    try {
      await c.send(text);
    } on BuddyError catch (e) {
      _error = e;
    } catch (_) {
      _error = const BuddyFailed('Something went wrong. Try again.');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _toEnd();
  }

  /// Shows an inline co-planner preview card right inside Buddy's sky room
  /// instead of kicking the user out to a blank plan pad.
  void _startLocal(String request) {
    AscentHaptics.selectionClick();
    setState(
      () => _inlinePlanRequest = request.trim().isEmpty
          ? 'Plan my day'
          : request.trim(),
    );
    _toEnd();
  }

  /// On the phone: **always asks confirmation first** and connects directly
  /// to Travel (real saved trips!), Promises, Medicine, Money, Vault, and
  /// Mindspace instead of blindly dumping typed text into Things!
  Future<void> _phoneSay(String text) async {
    final said = text.trim();
    if (said.isEmpty) return;
    final lower = said.toLowerCase();
    _input.clear();

    // 1. Explicit confirmation/cancel of a pending quick-add draft.
    final pendingQuick = _session.pendingQuickAddText;
    if (pendingQuick != null &&
        (lower == 'yes, add it' ||
            lower == 'add as a todo instead' ||
            lower == 'yes')) {
      _session.clearOptions();
      _hub.cancel();
      AscentHaptics.lightImpact();
      _session.say(BuddyTurn.user(said));
      await _commitQuickAdd(pendingQuick);
      return;
    }
    if (lower == 'cancel' &&
        (_session.pendingOptions.isNotEmpty || pendingQuick != null)) {
      _session.clearOptions();
      _hub.cancel();
      _session.say(BuddyTurn.user(said));
      _session.say(const BuddyTurn.assistant('Cancelled. Nothing was added.'));
      _toEnd();
      return;
    }

    if (buddyPlanAsk.hasMatch(said)) {
      _session.clearOptions();
      _hub.cancel();
      _startLocal(said);
      return;
    }
    AscentHaptics.lightImpact();
    _session.clearOptions();
    _session.say(BuddyTurn.user(said));
    _toEnd();

    // 2. Smart cross-feature Hub router (Travel + real DB trips, Promises,
    //    Medicine, Money, Vault, Mindspace, ambiguous short inputs).
    final hubRes = await _hub.resolve(said);
    if (!mounted) return;
    if (hubRes != null) {
      if (hubRes.command?.id == 'navigation.open') {
        final route = hubRes.command!.arguments['route'] as String?;
        if (route != null) {
          _session.say(BuddyTurn.assistant('Opening…'));
          _toEnd();
          context.push(route);
          return;
        }
      }
      if (hubRes.command?.id == 'tasks.create') {
        final title = hubRes.command!.arguments['title'] as String? ?? said;
        await _commitQuickAdd(title);
        return;
      }
      _session.say(
        BuddyTurn.assistant(hubRes.message ?? 'What would you like to do?'),
      );
      _session.setOptions(hubRes.options);
      _toEnd();
      return;
    }

    if (feelingIn(said) case final kind?) {
      final row = await takeDayOff(context, kind);
      if (!mounted) return;
      _session.say(
        BuddyTurn.assistant(
          '**${restTitle(kind, ref.read(userProfileStreamProvider).value?.name ?? '')}**'
          '\n\n${restDetail(kind, row.movedTasks.length)} '
          'Tell me on Home when you feel better and I’ll replan.',
        ),
      );
      _toEnd();
      return;
    }
    if (isBuddyQuestion(said)) {
      final pulse = await ref.read(buddyPulseProvider.future);
      if (!mounted) return;
      final now = DateTime.now();
      final trips = await ref.read(travelServiceProvider).trips();
      final trip = tripAsked(said, trips, now);
      final travel = trip != null
          ? '${trip.trip.name} is saved in Travel. Open it to check bookings, docs and checklist.'
          : bookingAnswer(
              said,
              await ref.read(bookingServiceProvider).bookings(),
              trips,
              now,
            );
      if (!mounted) return;
      final answer = travel == null ? buddyAnswer(pulse, said) : null;
      _session.say(
        BuddyTurn.assistant(
          travel ??
              (answer == null
                  ? 'On the phone I can answer about your day: what’s next, '
                        'what’s left, what slipped, water, medicine, free '
                        'time, tickets and trips. Add a Claude key for anything else.'
                  : [
                      '**${answer.text}**',
                      if (answer.detail != null) answer.detail!,
                    ].join('\n\n')),
        ),
      );
      _toEnd();
      return;
    }

    // 3. NEVER silently dump text into Things! Always ask confirmation first.
    _session.say(
      BuddyTurn.assistant(
        'Add **“$said”** to your Things / Reminders? I haven’t saved anything yet.',
      ),
    );
    _session.setOptions(const [
      'Yes, add it',
      'Open Travel',
      'Open Promises',
      'Cancel',
    ], quickAddText: said);
    _toEnd();
  }

  Future<void> _commitQuickAdd(String said) async {
    try {
      final receipt = await buddyQuickAdd(ref, said);
      if (!mounted) return;
      final lines = [
        for (final i in receipt.items) '**${i.title}** → ${i.destination}',
      ];
      _session.say(BuddyTurn.assistant('Done.\n\n${lines.join('\n\n')}'));
      final n = receipt.items.length;
      AscentSnackBar.undo(
        context,
        message: 'Added $n ${n == 1 ? 'thing' : 'things'}',
        onUndo: () async {
          await buddyQuickUndo(ref, receipt);
          _session.say(const BuddyTurn.assistant('Undone.'));
        },
      );
    } on ArgumentError catch (e) {
      _session.say(BuddyTurn.assistant('${e.message}'));
    } catch (_) {
      _session.say(
        const BuddyTurn.assistant('I couldn’t add that. Nothing changed.'),
      );
    }
    _toEnd();
  }

  Future<void> _menu(BuddyConversation c) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Buddy',
      actions: const [
        AscentAction('new', 'New conversation', AppIcons.refresh),
        AscentAction('key', 'Change API key', AppIcons.key),
        AscentAction(
          'remove',
          'Remove API key',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'new':
        await c.reset();
        setState(() => _error = null);
      case 'key':
      case 'remove':
        await ref.read(buddyKeyStoreProvider).clear();
        ref.invalidate(buddyConversationProvider);
    }
  }

  @override
  Widget build(BuildContext context) =>
      BuddyLook(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final t = context.tokens;
    final name = ref.watch(assistantNameProvider);
    final conv = ref.watch(buddyConversationProvider);
    // Loaded ahead, so on-phone plans use the lengths they usually pick.
    ref.watch(buddyUsualLengthsProvider);
    final c = conv.value;
    if (!conv.isLoading && widget.prompt != null && !_sentInitial) {
      _sentInitial = true;
      final prompt = widget.prompt!;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => c != null ? _send(c, prompt) : _phoneSay(prompt),
      );
    }
    return AscentScaffold(
      title: name,
      subtitle: c == null ? 'Planning on your phone' : 'Your buddy',
      backgroundColor: Colors.transparent,
      actions: [
        AscentButton.icon(
          key: const ValueKey('buddy_plans'),
          icon: AppIcons.eventNote,
          tooltip: 'Plans',
          onPressed: () => context.push(yourPlansRoute),
        ),
        AscentButton.icon(
          key: const ValueKey('buddy_commands'),
          icon: AppIcons.bolt,
          tooltip: 'Quick commands',
          onPressed: () => context.push(AscentRoutes.quickCommands),
        ),
        if (c != null) ...[
          AscentButton.icon(
            key: const ValueKey('buddy_memory'),
            icon: AppIcons.psychology,
            tooltip: 'What $name remembers',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BuddyLook(
                  child: _MemoryPage(name: name, memory: c.memory),
                ),
              ),
            ),
          ),
          AscentButton.icon(
            key: const ValueKey('buddy_menu'),
            icon: AppIcons.moreHoriz,
            tooltip: 'More',
            onPressed: () => _menu(c),
          ),
        ],
      ],
      body: conv.isLoading && c == null
          ? const Center(child: CupertinoActivityIndicator())
          : c == null && _showConnect
          ? _Connect(name: name)
          : c == null
          ? Column(
              children: [
                Expanded(
                  child: _PhoneWelcome(
                    name: name,
                    turns: _session.turns,
                    options: _session.pendingOptions,
                    scroll: _scroll,
                    onPick: _startLocal,
                    onSay: _phoneSay,
                    onConnect: () => setState(() => _showConnect = true),
                  ),
                ),
                if (_inlinePlanRequest != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: BuddyInlinePlanCard(
                      request: _inlinePlanRequest!,
                      onDismiss: () =>
                          setState(() => _inlinePlanRequest = null),
                    ),
                  ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    child: AscentComposer(
                      controller: _input,
                      edge: BuddyPalette.mark,
                      hint: 'Plan my day, or call mom at 6…',
                      listening: isVoiceListening,
                      onMic: () => toggleComposerVoice(_input),
                      onSend: _phoneSay,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              children: [
                if (_latestPlan(c.turns) case final BuddyTurn plan)
                  BuddyPlanSteps(
                    step: c.isApplied(plan.planId!)
                        ? 2
                        : plan.ready
                        ? 1
                        : 0,
                  ),
                if (_draft(c) case final Map<String, dynamic> draft)
                  BuddyDraftBar(plan: draft),
                Expanded(child: _chat(c, name, t)),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    child: AscentComposer(
                      controller: _input,
                      edge: BuddyPalette.mark,
                      hint: 'Ask $name or say what to plan…',
                      busy: _busy,
                      listening: isVoiceListening,
                      onMic: () => toggleComposerVoice(_input),
                      onSend: (text) => _send(c, text),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// The newest plan Buddy is building (re-plans are separate cards).
  static BuddyTurn? _latestPlan(List<BuddyTurn> turns) {
    for (final t in turns.reversed) {
      if (t.role == 'plan' && t.plan?['replan'] != true) return t;
    }
    return null;
  }

  /// Plans already shown morphing in, so they don't morph again.
  final _morphed = <String>{};

  /// A plan turn as the chat shows it. Re-plans and added plans are cards;
  /// the newest plan is the living card (morphing from the version before
  /// it the first time); earlier versions are small pills you can go back
  /// to; a draft still taking shape shows only in the bar above the chat.
  Widget _planTurn(
    List<BuddyTurn> turns,
    BuddyTurn turn, {
    required bool Function(String id) isApplied,
    required ValueChanged<Map<String, dynamic>> onChanged,
    required VoidCallback onApply,
  }) {
    final plan = turn.plan!;
    final id = turn.planId!;
    if (plan['replan'] == true) {
      return BuddyPlanCard(
        key: ValueKey('buddy_plan_$id'),
        plan: plan,
        applied: isApplied(id),
        onApply: onApply,
      );
    }
    final plans = [
      for (final t in turns)
        if (t.role == 'plan' && t.plan?['replan'] != true) t,
    ];
    // Drafts on the way don't count as versions; only the newest shows.
    final versions = [
      for (final t in plans)
        if (t.ready || identical(t, plans.last)) t,
    ];
    final n = versions.indexWhere((t) => t.planId == id);
    if (n < 0) return const SizedBox.shrink();
    final latest = identical(versions.last, turn) || versions.last.planId == id;
    if (isApplied(id)) {
      return BuddyPlanCard(
        key: ValueKey('buddy_plan_$id'),
        plan: plan,
        applied: true,
        version: n + 1,
        onApply: onApply,
      );
    }
    if (!latest) {
      return BuddyPlanPill(
        key: ValueKey('buddy_pill_$id'),
        plan: plan,
        version: n + 1,
        onRestore: () =>
            onChanged({...plan, 'ready': true, 'change': 'Back to v${n + 1}'}),
      );
    }
    if (!turn.ready) return const SizedBox.shrink();
    final previous = n > 0 && _morphed.add(id) ? versions[n - 1].plan : null;
    return BuddyPlanCard(
      key: ValueKey('buddy_plan_$id'),
      plan: plan,
      applied: false,
      previous: previous,
      version: versions.length > 1 || plan['change'] != null ? n + 1 : null,
      onChanged: onChanged,
      onApply: onApply,
    );
  }

  /// The plan still taking shape, shown pinned above the chat.
  Map<String, dynamic>? _draft(BuddyConversation c) {
    final latest = _latestPlan(c.turns);
    if (latest == null || latest.ready || c.isApplied(latest.planId!)) {
      return null;
    }
    return latest.plan;
  }

  Future<void> _apply(BuddyConversation c, BuddyTurn turn) async {
    AscentHaptics.lightImpact();
    final n = await c.apply(turn.planId!, turn.plan!);
    if (!mounted) return;
    ref.invalidate(buddyUsualLengthsProvider);
    setState(() {});
    AscentSnackBar.undo(
      context,
      message: turn.plan!['replan'] == true
          ? 'Moved $n ${n == 1 ? 'to-do' : 'to-dos'}'
          : 'Added $n ${n == 1 ? 'thing' : 'things'} to your day',
      onUndo: () async {
        await c.undo(turn.planId!);
        if (mounted) setState(() {});
      },
    );
  }

  /// A tap answer. Quick changes ("Start 30 min later", "Lighter"…) change
  /// the times on the living card at once; anything else is said to Buddy.
  Future<void> _pick(BuddyConversation c, String r) async {
    final latest = _latestPlan(c.turns);
    if (latest != null && latest.ready && !c.isApplied(latest.planId!)) {
      if (planTweaked(latest.plan!, r) case final tweaked?) {
        await c.editPlan(latest.planId!, tweaked);
        if (mounted) setState(() {});
        return;
      }
    }
    await _send(c, r);
  }

  /// What's next once a plan is in your day.
  Widget _afterAdd({
    required String? plan,
    required VoidCallback onPlanTomorrow,
    required VoidCallback onNewPlan,
  }) => BuddyAfterAdd(
    onSeePlan: plan == null ? null : () => context.push(planRoute(plan)),
    onSeeDay: () => context.go(AscentRoutes.things),
    onPlanTomorrow: onPlanTomorrow,
    onNewPlan: onNewPlan,
    onHome: () => context.go(AscentRoutes.home),
  );

  /// What the person last typed, to carry into on-phone planning.
  static String? _lastAsked(BuddyConversation c) {
    for (final t in c.turns.reversed) {
      if (t.role == 'user') return t.text;
    }
    return null;
  }

  Widget _chat(BuddyConversation c, String name, AscentTokens t) {
    final turns = c.turns;
    final latest = _latestPlan(turns);
    final last = turns.isEmpty ? null : turns.last;
    final children = <Widget>[
      if (turns.isNotEmpty)
        BuddyPulseCard(onPlan: () => _send(c, 'Plan my day')),
      if (turns.isEmpty) _Welcome(name: name, onPick: (p) => _send(c, p)),
      for (final turn in turns)
        switch (turn.role) {
          'user' => _UserBubble(text: turn.text),
          'plan' => _planTurn(
            turns,
            turn,
            isApplied: c.isApplied,
            onChanged: (plan) async {
              await c.editPlan(latest!.planId!, plan);
              if (mounted) setState(() {});
            },
            onApply: () => _apply(c, turn),
          ),
          _ => _Reply(text: turn.text),
        },
      if (!_busy && latest != null && c.isApplied(latest.planId!))
        _afterAdd(
          plan: c.savedPlan(latest.planId!),
          onPlanTomorrow: () => _send(c, 'Plan tomorrow'),
          onNewPlan: () async {
            await c.reset();
            if (mounted) setState(() => _error = null);
          },
        )
      else if (!_busy &&
          last != null &&
          last.role == 'assistant' &&
          last.replies.isNotEmpty)
        BuddyQuickReplies(replies: last.replies, onPick: (r) => _pick(c, r))
      else if (!_busy &&
          latest != null &&
          latest.ready &&
          identical(last, latest))
        // A fresh plan always offers the quick changes, applied on the card.
        BuddyQuickReplies(
          replies: const [planTweakLater, planTweakBreak, planTweakLighter],
          onPick: (r) => _pick(c, r),
        ),
      if (_busy)
        Padding(
          key: const ValueKey('buddy_thinking'),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              const CupertinoActivityIndicator(radius: 8),
              const SizedBox(width: 10),
              Text(
                '$name is looking at your days…',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],
          ),
        ),
      if (!_busy && c.lastStop == 'refusal')
        _Note(text: 'I can’t help with that one. Try asking another way.'),
      if (!_busy && c.lastStop == 'max_tokens')
        _Note(text: 'That answer got long and was cut short. Ask me to go on.'),
      if (_error != null) _Note(text: _error!.message, danger: true),
      if (_error is BuddyOffline)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.tonal(
              key: const ValueKey('buddy_plan_on_phone'),
              compact: true,
              icon: AppIcons.eventNote,
              label: 'Plan on my phone instead',
              onPressed: () => _startLocal(_lastAsked(c) ?? 'Plan my day'),
            ),
          ),
        ),
    ];
    return ListView(
      key: const ValueKey('buddy_chat'),
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: children,
    );
  }
}

/// No key: Buddy still plans, on the phone. A key is an optional upgrade.
class _PhoneWelcome extends StatelessWidget {
  const _PhoneWelcome({
    required this.name,
    required this.turns,
    this.options = const [],
    required this.scroll,
    required this.onPick,
    required this.onSay,
    required this.onConnect,
  });
  final String name;
  final List<BuddyTurn> turns;
  final List<String> options;
  final ScrollController scroll;
  final ValueChanged<String> onPick;

  /// Says something that isn't a plan (a question about today).
  final ValueChanged<String> onSay;
  final VoidCallback onConnect;

  static const _starters = [
    (AppIcons.wbSunny, 'Plan my day'),
    (AppIcons.nightsStay, 'Plan my evening'),
    (AppIcons.calendarToday, 'Plan tomorrow'),
  ];

  /// The plan that fits the hour comes first: the day in the morning,
  /// the evening later on, tomorrow at night.
  static List<(IconData, String)> _byHour(int h) {
    final first = h >= 5 && h < 12
        ? 0
        : h >= 12 && h < 20
        ? 1
        : 2;
    return [
      _starters[first],
      for (final (i, x) in _starters.indexed)
        if (i != first) x,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return LayoutBuilder(
      builder: (context, box) => ListView(
        key: const ValueKey('buddy_phone_welcome'),
        controller: scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ConstrainedBox(
            // Alone, the hello sits in the middle, like a fresh chat.
            constraints: BoxConstraints(
              minHeight: turns.isEmpty ? box.maxHeight - 40 : 0,
            ),
            child: _Hello(
              name: name,
              starters: [
                for (final (icon, label) in _byHour(DateTime.now().hour))
                  (icon, label, () => onPick(label)),
                (
                  AppIcons.checklist,
                  'What’s left today?',
                  () => onSay('What’s left today?'),
                ),
              ],
              footer: AscentButton.ghost(
                key: const ValueKey('buddy_connect_open'),
                compact: true,
                icon: AppIcons.key,
                label: 'Add chat and memory with Claude',
                onPressed: onConnect,
              ),
            ),
          ),
          if (turns.isNotEmpty) ...[
            _ChatDateDivider(
              label: DateFormat('d MMM, h:mm a').format(DateTime.now()),
            ),
            const SizedBox(height: 4),
          ],
          for (final turn in turns)
            turn.role == 'user'
                ? _UserBubble(text: turn.text)
                : _Reply(text: turn.text),
          if (options.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final opt in options)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => onSay(opt),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: opt == options.first && opt != 'Cancel'
                              ? t.actionFill
                              : t.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: opt == options.first && opt != 'Cancel'
                                ? t.actionFill
                                : t.action.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          opt,
                          style: AscentTextStyles.meta.copyWith(
                            color: opt == options.first && opt != 'Cancel'
                                ? t.onAction
                                : t.action,
                            fontSize: 12.6,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (turns.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Plans, questions or “call mom at 6”: just type below.',
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
            ),
        ],
      ),
    );
  }
}

/// No key yet: what the buddy is, and where to paste the key.
class _Connect extends ConsumerStatefulWidget {
  const _Connect({required this.name});
  final String name;

  @override
  ConsumerState<_Connect> createState() => _ConnectState();
}

class _ConnectState extends ConsumerState<_Connect> {
  final _key = TextEditingController();
  bool _show = false, _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _key.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final k = _key.text.trim();
    if (!k.startsWith('sk-ant-') || k.length < 30) {
      setState(() => _error = 'Paste the whole key; it starts with sk-ant-');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(buddyKeyStoreProvider).save(k);
      ref.invalidate(buddyConversationProvider);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not store the key safely on this phone.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget point(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: t.action),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AscentTextStyles.row.copyWith(color: t.label),
            ),
          ),
        ],
      ),
    );
    return Column(
      key: const ValueKey('buddy_connect'),
      children: [
        Expanded(
          child: ScrollEdgeFade(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              children: [
                // Today's nudges work without a key or a connection.
                const BuddyPulseCard(),
                const SizedBox(height: 16),
                Text(
                  'Make ${widget.name} your buddy',
                  style: AscentTextStyles.greeting.copyWith(color: t.label),
                ),
                const SizedBox(height: 14),
                point(
                  AppIcons.checkCircleOutline,
                  'Plans your day, workouts, work and trips around what you already '
                  'have. You tap Apply; nothing changes on its own.',
                ),
                point(
                  AppIcons.psychology,
                  'Remembers your routine and goals, and you can see and edit '
                  'everything it remembers.',
                ),
                point(
                  AppIcons.lockOutline,
                  'Uses your own Anthropic key. Only what a question needs is sent; '
                  'the key is locked with this phone’s keystore.',
                ),
                const SizedBox(height: 10),
                Text(
                  'Anthropic API key',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                AppTextField(
                  key: const ValueKey('buddy_key_field'),
                  controller: _key,
                  hintText: 'sk-ant-…',
                  obscureText: !_show,
                  prefixIcon: const Icon(AppIcons.key, size: 20),
                  suffixIcon: IconButton(
                    tooltip: _show ? 'Hide key' : 'Show key',
                    icon: Icon(
                      _show ? AppIcons.visibilityOff : AppIcons.visibility,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                  onSubmitted: (_) => _save(),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      _error!,
                      style: AscentTextStyles.meta.copyWith(color: t.danger),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  'Create one at console.anthropic.com → API keys. Usage is billed '
                  'to your Anthropic account.',
                  style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
                ),
              ],
            ),
          ),
        ),
        AscentPinnedFooter(
          child: AscentButton.primary(
            key: const ValueKey('buddy_connect_save'),
            label: 'Connect',
            expanded: true,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ),
      ],
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.name, required this.onPick});
  final String name;
  final ValueChanged<String> onPick;

  static const _starters = [
    (AppIcons.wbSunny, 'Plan my day'),
    (AppIcons.fitnessCenter, 'Plan my workouts this week'),
    (AppIcons.flightTakeoff, 'Help me plan a trip'),
    (AppIcons.barChart, 'How am I doing this week?'),
  ];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: _Hello(
      name: name,
      starters: [
        for (final (icon, label) in _starters)
          (icon, label, () => onPick(label)),
      ],
    ),
  );
}

/// The person's name, read once for the hello (a one-off read, so
/// closing Buddy leaves no live query behind).
final _helloNameProvider = FutureProvider.autoDispose<String>(
  (ref) async =>
      (await ref.watch(userProfileDaoProvider).getProfile())?.name ?? '',
);

/// The first thing Buddy shows, calm like a fresh chat: its mark, a
/// greeting by name, one question, four starters in a grid, how it
/// works in one line, and the record when there is one.
class _Hello extends ConsumerWidget {
  const _Hello({required this.name, required this.starters, this.footer});
  final String name;
  final List<(IconData, String, VoidCallback)> starters;
  final Widget? footer;

  static String _greeting(int h) => h >= 5 && h < 12
      ? 'Good morning'
      : h >= 12 && h < 17
      ? 'Good afternoon'
      : h >= 17 && h < 21
      ? 'Good evening'
      : 'Hi';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final who = (ref.watch(_helloNameProvider).value ?? '')
        .trim()
        .split(' ')
        .first;
    final first = who.isEmpty
        ? ''
        : '${who[0].toUpperCase()}${who.substring(1)}';
    final hello = _greeting(DateTime.now().hour);
    return Column(
      key: const ValueKey('buddy_hello'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: BuddyMark(size: 52)),
        const SizedBox(height: 16),
        Text(
          first.isEmpty ? '$hello.' : '$hello, $first.',
          textAlign: TextAlign.center,
          style: AscentTextStyles.greeting.copyWith(color: t.label),
        ),
        const SizedBox(height: 4),
        Text(
          'What should we plan?',
          textAlign: TextAlign.center,
          style: AscentTextStyles.section.copyWith(
            color: t.labelSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: AscentButton.ghost(
            key: const ValueKey('buddy_write_plan'),
            compact: true,
            label: 'Write a plan',
            icon: AppIcons.editNote,
            onPressed: () => openPlanPad(context),
          ),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, box) {
            final two =
                box.maxWidth >= 300 &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.3;
            final w = two ? (box.maxWidth - 10) / 2 : box.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (icon, label, onTap) in starters)
                  SizedBox(
                    width: w,
                    child: _Starter(icon: icon, label: label, onTap: onTap),
                  ),
              ],
            );
          },
        ),
        const _RecordStrip(),
        if (footer != null) ...[
          const SizedBox(height: 12),
          Center(child: footer!),
        ],
      ],
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(top: 10, left: 52),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: t.actionFill,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Text(
          text,
          style: AscentTextStyles.row.copyWith(color: t.onAction, height: 1.38),
        ),
      ),
    );
  }
}

/// Subtle hairline timestamp divider matching the calm reference chat layout.
class _ChatDateDivider extends StatelessWidget {
  const _ChatDateDivider({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(child: Divider(height: 1, color: t.separator)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              style: AscentTextStyles.caption.copyWith(
                color: t.labelTertiary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(child: Divider(height: 1, color: t.separator)),
        ],
      ),
    );
  }
}

/// Buddy's answer: a crisp hairline-bordered white card on the calm chat
/// canvas (matching the clean peer-to-peer reference look).
class _Reply extends ConsumerWidget {
  const _Reply({required this.text});
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final base = AscentTextStyles.row.copyWith(color: t.label, height: 1.45);
    return Padding(
      padding: const EdgeInsets.only(top: 10, right: 36),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomRight: Radius.circular(18),
              bottomLeft: Radius.circular(6),
            ),
            border: Border.all(color: t.separator),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BuddyMark(size: 18),
                  const SizedBox(width: 6),
                  Text(
                    ref.watch(assistantNameProvider),
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              MarkdownBody(
                data: text,
                styleSheet: MarkdownStyleSheet(
                  p: base,
                  listBullet: base,
                  strong: base.copyWith(fontWeight: FontWeight.w700),
                  blockSpacing: 8,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, this.danger = false});
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const ValueKey('buddy_note'),
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: AscentTextStyles.meta.copyWith(
          color: danger ? t.danger : t.labelSecondary,
        ),
      ),
    );
  }
}

/// Everything the buddy remembers, each with a delete button.
class _MemoryPage extends StatefulWidget {
  const _MemoryPage({required this.name, required this.memory});
  final String name;
  final BuddyMemory memory;

  @override
  State<_MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<_MemoryPage> {
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final facts = widget.memory.facts.reversed.toList();
    return AscentScaffold(
      title: 'What ${widget.name} remembers',
      body: facts.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Nothing yet. Tell ${widget.name} about your routine, goals '
                'or preferences and it will remember them here.',
                style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
              ),
            )
          : ListView(
              key: const ValueKey('buddy_memory_list'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                for (final f in facts)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.separator),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            f.text,
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                        ),
                        AscentButton.icon(
                          key: ValueKey('buddy_forget_${f.id}'),
                          icon: AppIcons.deleteOutline,
                          tooltip: 'Forget this',
                          onPressed: () async {
                            await widget.memory.remove(f.id);
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// One starter row: an icon, what to ask, and an arrow.
class _Starter extends StatelessWidget {
  const _Starter({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: t.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('buddy_start_$label'),
        onTap: () {
          AscentHaptics.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 84),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, size: 20, color: t.action),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: AscentTextStyles.label.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w500,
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

/// How your plans with Buddy have been going, turning like a ticker:
/// a streak, plans kept, your best time of day, what tends to slip.
/// Hidden until there's a finished plan to learn from.
class _RecordStrip extends ConsumerWidget {
  const _RecordStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final lines = ref.watch(planRecordProvider).value?.lines ?? const [];
    if (lines.isEmpty) return const SizedBox.shrink();
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => context.push(yourPlansRoute),
      child: Container(
        key: const ValueKey('buddy_record'),
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'YOUR RECORD',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const Spacer(),
                Icon(AppIcons.chevronRight, size: 16, color: t.labelTertiary),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < lines.take(2).length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              Row(
                children: [
                  Icon(AppIcons.insights, size: 15, color: t.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      lines[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
