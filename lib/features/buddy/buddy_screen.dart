import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_agent.dart';
import '../../core/buddy/buddy_key.dart';
import '../../core/buddy/buddy_tools.dart';
import '../../core/buddy/claude_client.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_composer.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'buddy_pulse_card.dart';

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

class _BuddyScreenState extends ConsumerState<BuddyScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  BuddyError? _error;
  bool _sentInitial = false;

  @override
  void dispose() {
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
  Widget build(BuildContext context) {
    final t = context.tokens;
    final name = ref.watch(assistantNameProvider);
    final conv = ref.watch(buddyConversationProvider);
    final c = conv.value;
    if (c != null && widget.prompt != null && !_sentInitial) {
      _sentInitial = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _send(c, widget.prompt!),
      );
    }
    return AscentBackdrop(
      tone: BackdropTone.riya,
      child: AscentScaffold(
        title: name,
        subtitle: 'Your buddy',
        backgroundColor: Colors.transparent,
        actions: [
          if (c != null) ...[
            AscentButton.icon(
              key: const ValueKey('buddy_memory'),
              icon: AppIcons.psychology,
              tooltip: 'What $name remembers',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _MemoryPage(name: name, memory: c.memory),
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
            : c == null
            ? _Connect(name: name)
            : Column(
                children: [
                  Expanded(child: _chat(c, name, t)),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      child: AscentComposer(
                        controller: _input,
                        hint: 'Ask $name or say what to plan…',
                        busy: _busy,
                        onSend: (text) => _send(c, text),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _chat(BuddyConversation c, String name, AscentTokens t) {
    final turns = c.turns;
    final children = <Widget>[
      BuddyPulseCard(onPlan: () => _send(c, 'Plan my day')),
      if (turns.isEmpty) _Welcome(name: name, onPick: (p) => _send(c, p)),
      for (final turn in turns)
        switch (turn.role) {
          'user' => _UserBubble(text: turn.text),
          'plan' => _PlanCard(
            plan: turn.plan!,
            applied: c.isApplied(turn.planId!),
            onApply: () async {
              final n = await c.apply(turn.planId!, turn.plan!);
              if (!mounted) return;
              setState(() {});
              AscentSnackBar.undo(
                context,
                message: turn.plan!['replan'] == true
                    ? 'Moved $n ${n == 1 ? 'to-do' : 'to-dos'}'
                    : 'Added $n ${n == 1 ? 'item' : 'items'}',
                onUndo: () async {
                  await c.undo(turn.planId!);
                  if (mounted) setState(() {});
                },
              );
            },
          ),
          _ => _Reply(text: turn.text),
        },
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
    return ListView(
      key: const ValueKey('buddy_connect'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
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
        const SizedBox(height: 18),
        AscentButton.primary(
          key: const ValueKey('buddy_connect_save'),
          label: 'Connect',
          icon: AppIcons.check,
          expanded: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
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
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hey, I’m $name.',
            style: AscentTextStyles.greeting.copyWith(color: t.label),
          ),
          const SizedBox(height: 6),
          Text(
            'I can see your things, reminders, medicine, water, focus, money '
            'and trips. Tell me about your routine and goals and I’ll plan '
            'around them.',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 16),
          for (final (icon, label) in _starters)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: t.surface,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: t.separator),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('buddy_start_$label'),
                  onTap: () => onPick(label),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Icon(icon, size: 20, color: t.action),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              label,
                              style: AscentTextStyles.row.copyWith(
                                color: t.label,
                              ),
                            ),
                          ),
                          Icon(
                            AppIcons.arrowForward,
                            size: 18,
                            color: t.action,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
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
        margin: const EdgeInsets.only(top: 12, left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: t.actionTint,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(text, style: AscentTextStyles.row.copyWith(color: t.label)),
      ),
    );
  }
}

class _Reply extends StatelessWidget {
  const _Reply({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = AscentTextStyles.row.copyWith(color: t.label, height: 1.45);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: MarkdownBody(
        data: text,
        styleSheet: MarkdownStyleSheet(
          p: base,
          listBullet: base,
          strong: base.copyWith(fontWeight: FontWeight.w700),
          blockSpacing: 8,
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

/// A plan the buddy proposed: items by day, then Apply.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.applied,
    required this.onApply,
  });
  final Map<String, dynamic> plan;
  final bool applied;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final replan = plan['replan'] == true;
    final items =
        [
          for (final i in (plan['items'] as List? ?? const []))
            Map<String, dynamic>.from(i as Map),
        ]..sort(
          (a, b) => '${a['date']} ${a['time'] ?? ''}'.compareTo(
            '${b['date']} ${b['time'] ?? ''}',
          ),
        );
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final i in items) {
      byDay.putIfAbsent(i['date'] as String? ?? '', () => []).add(i);
    }
    String dayLabel(String ymd) {
      final d = DateTime.tryParse(ymd);
      return d == null ? ymd : DateFormat('EEE d MMM').format(d);
    }

    String timeLabel(String? hm) {
      if (hm == null) return 'Any time';
      final p = hm.split(':');
      if (p.length != 2) return hm;
      final d = DateTime(
        2000,
        1,
        1,
        int.tryParse(p[0]) ?? 0,
        int.tryParse(p[1]) ?? 0,
      );
      return DateFormat('h:mm a').format(d).toLowerCase();
    }

    return Container(
      key: const ValueKey('buddy_plan'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                replan ? AppIcons.eventRepeat : AppIcons.eventNote,
                size: 20,
                color: t.action,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  plan['title'] as String? ?? 'Plan',
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
              Text(
                '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],
          ),
          for (final entry in byDay.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                dayLabel(entry.key),
                style: AscentTextStyles.meta.copyWith(
                  color: t.action,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final i in entry.value)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 66,
                      child: Text(
                        timeLabel(i['time'] as String?),
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                    ),
                    Icon(
                      i['kind'] == 'reminder'
                          ? AppIcons.notificationsNone
                          : AppIcons.checkCircleOutline,
                      size: 16,
                      color: i['kind'] == 'reminder' ? t.warning : t.action,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [
                          i['title'] as String? ?? '',
                          if ((i['minutes'] as num?) != null)
                            '${i['minutes']} min',
                        ].join(' · '),
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          applied
              ? Row(
                  children: [
                    Icon(AppIcons.checkCircle, size: 18, color: t.success),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        replan
                            ? 'Moved to the new times'
                            : 'Added to your Things and Reminders',
                        style: AscentTextStyles.meta.copyWith(color: t.success),
                      ),
                    ),
                  ],
                )
              : AscentButton.primary(
                  key: const ValueKey('buddy_apply'),
                  label: replan ? 'Move them' : 'Apply plan',
                  icon: AppIcons.check,
                  expanded: true,
                  onPressed: onApply,
                ),
        ],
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
