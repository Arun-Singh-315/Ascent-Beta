import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/form_step.dart';
import '../../shared/widgets/icon_tile.dart';
import '../../shared/widgets/step_flow.dart';
import 'promise_copy.dart';
import 'widgets/promise_hero.dart';
import '../../app/theme/ascent_tokens.dart';
import 'widgets/promise_calendar.dart';

/// Opens the promise sheet: new when [editing] is null, else edit.
Future<void> showPromiseSheet(
  BuildContext context, {
  PromiseView? editing,
  String initial = '',
}) => Navigator.of(context, rootNavigator: true).push<void>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => PromiseSheet(editing: editing, initial: initial),
  ),
);

/// Opens one promise's detail: its days, numbers and actions.
Future<void> showPromiseDetail(BuildContext context, String id) =>
    showAscentSheet<void>(
      context: context,
      fullScreen: true,
      builder: (_) => PromiseDetailSheet(id: id),
    );

String _timeLabel(BuildContext context, int minute) => MaterialLocalizations.of(
  context,
).formatTimeOfDay(TimeOfDay(hour: minute ~/ 60, minute: minute % 60));

/// Making a promise, one question at a time: what kind, what (and why),
/// how long with how much grace, a nudge, then a check. Only the "what" is
/// needed; every other step has a default. Editing skips the kind.
class PromiseSheet extends ConsumerStatefulWidget {
  const PromiseSheet({super.key, this.editing, this.initial = ''});
  final PromiseView? editing;
  final String initial;

  @override
  ConsumerState<PromiseSheet> createState() => _PromiseSheetState();
}

class _PromiseSheetState extends ConsumerState<PromiseSheet> {
  late final TextEditingController _title;
  late final TextEditingController _why;
  PromiseKind _kind = PromiseKind.daily;
  int _target = 3;
  int? _length = 21;
  int? _grace;
  int? _nudge;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.editing?.promise;
    _title = TextEditingController(text: p?.title ?? widget.initial);
    _why = TextEditingController(text: p?.why ?? '');
    if (p != null) {
      _length = p.lengthDays;
      _nudge = p.nudgeMinute;
      _kind = PromiseKind.from(p.kind);
      _target = p.target ?? 3;
      _grace = p.gracePerWeek;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _why.dispose();
    super.dispose();
  }

  Future<void> _toggleNudge(bool on) async {
    if (!on) {
      setState(() => _nudge = null);
      return;
    }
    // Ask for notifications only now, when the nudge is wanted (§1.3).
    var allowed = true;
    try {
      allowed = await NotificationService.instance.requestPermissions();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _nudge = 21 * 60);
    if (!allowed) {
      AscentSnackBar.show(
        context,
        message:
            'Notifications are off, so the nudge stays quiet. '
            'You can still check in from Home.',
      );
    }
  }

  Future<void> _pickNudge() async {
    final current = _nudge ?? 21 * 60;
    final t = await showAscentTimePicker(
      context: context,
      helpText: 'Nudge me at',
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (t != null && mounted) setState(() => _nudge = t.hour * 60 + t.minute);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Write what you promise, e.g. Walk 20 minutes.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final service = ref.read(promiseServiceProvider);
    try {
      if (_isEdit) {
        await service.edit(
          widget.editing!.id,
          title: _title.text,
          why: Value(_why.text),
          lengthDays: Value(_length),
          nudgeMinute: Value(_nudge),
        );
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final id = await service.create(
        title: _title.text,
        lengthDays: _length,
        nudgeMinute: _nudge,
        why: _why.text,
        kind: _kind,
        target: _kind == PromiseKind.weekly ? _target : null,
        gracePerWeek: _grace,
      );
      HapticFeedback.lightImpact();
      if (!mounted) return;
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      if (root.mounted) {
        AscentSnackBar.undo(
          root,
          message: 'Promise made. Day 1 starts today.',
          onUndo: () => service.delete(id),
        );
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _lengthHint(int? l) => switch (l) {
    7 => 'A one-week test. Good for trying something new.',
    21 => 'Three weeks: long enough to start a habit.',
    30 => 'A full month.',
    66 => 'About how long a habit takes to feel automatic.',
    null => 'No end date. Keep going as long as it helps.',
    _ => '$l days.',
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final copy = promiseKindCopy(_kind);
    final graceLabel = switch (_grace) {
      0 => 'No grace days',
      2 => '2 grace days a week',
      _ => '1 grace day a week',
    };
    final steps = <FlowStep>[
      if (!_isEdit)
        FlowStep(
          title: 'What kind of promise?',
          hint: 'Pick one, or start with a ready-made pack.',
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final k in PromiseKind.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _KindCard(
                    kind: k,
                    selected: _kind == k,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _kind = k);
                    },
                  ),
                ),
              const SizedBox(height: AppSpace.s8),
              AscentButton.tonal(
                key: const ValueKey('promise_packs'),
                label: 'Start with a pack',
                icon: AppIcons.autoAwesomeMosaic,
                expanded: true,
                onPressed: () async {
                  final added = await showPromisePacks(context);
                  if (added && context.mounted) Navigator.of(context).pop();
                },
              ),
            ],
          ),
        ),
      FlowStep(
        title: switch (_kind) {
          PromiseKind.avoid => 'What will you stay away from?',
          PromiseKind.weekly => 'What, and how often?',
          PromiseKind.byTime => 'What, and by when?',
          PromiseKind.daily => 'What will you do every day?',
        },
        hint: 'Small and clear works best.',
        canContinue: _title.text.trim().isNotEmpty,
        builder: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              key: const ValueKey('promise_title'),
              controller: _title,
              autofocus: true,
              hintText: copy.hint,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() => _error = null),
            ),
            if (!_isEdit) ...[
              const SizedBox(height: AppSpace.s12),
              Wrap(
                spacing: AppSpace.s8,
                runSpacing: AppSpace.s8,
                children: [
                  for (final s in promiseStarters)
                    AppChip(
                      key: ValueKey('promise_example_$s'),
                      label: s,
                      onTap: () => setState(() => _title.text = s),
                    ),
                ],
              ),
            ],
            if (_kind == PromiseKind.weekly) ...[
              const SizedBox(height: AppSpace.s20),
              Text(
                'Times a week',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: AppSpace.s8),
              Wrap(
                spacing: AppSpace.s8,
                runSpacing: AppSpace.s8,
                children: [
                  for (var n = 1; n <= 6; n++)
                    AppChip(
                      key: ValueKey('promise_target_$n'),
                      label: '$n×',
                      isSelected: _target == n,
                      onTap: () => setState(() => _target = n),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpace.s20),
            AppTextField(
              key: const ValueKey('promise_why'),
              controller: _why,
              hintText: 'Why it matters (optional), e.g. for my health',
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 4),
            Text(
              'Shown on hard days.',
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
          ],
        ),
      ),
      FlowStep(
        title: 'For how long?',
        builder: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                for (final l in promiseLengths)
                  AppChip(
                    key: ValueKey('promise_length_${l ?? 'ongoing'}'),
                    label: promiseLengthLabel(l),
                    isSelected: _length == l,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _length = l);
                    },
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.s8),
            Text(
              _lengthHint(_length),
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            if (_kind != PromiseKind.weekly && !_isEdit) ...[
              const SizedBox(height: AppSpace.s20),
              Text(
                'Grace days',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: AppSpace.s8),
              Wrap(
                spacing: AppSpace.s8,
                runSpacing: AppSpace.s8,
                children: [
                  for (final (g, label) in [
                    (0, 'None'),
                    (null, '1 a week'),
                    (2, '2 a week'),
                  ])
                    AppChip(
                      key: ValueKey('promise_grace_${g ?? 1}'),
                      label: label,
                      isSelected: _grace == g,
                      onTap: () => setState(() => _grace = g),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'A missed day uses a grace day, so your streak carries on.',
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
            ],
          ],
        ),
      ),
      FlowStep(
        title: 'A daily nudge?',
        hint: 'Optional. One quiet reminder to check in.',
        builder: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AscentSwitchRow(
              key: const ValueKey('promise_nudge_switch'),
              title: 'Nudge me',
              value: _nudge != null,
              onChanged: _toggleNudge,
            ),
            if (_nudge != null) ...[
              const SizedBox(height: AppSpace.s8),
              Align(
                alignment: Alignment.centerLeft,
                child: AscentButton.tonal(
                  key: const ValueKey('promise_nudge_time'),
                  label: 'At ${_timeLabel(context, _nudge!)}',
                  icon: AppIcons.schedule,
                  compact: true,
                  onPressed: _pickNudge,
                ),
              ),
            ],
          ],
        ),
      ),
      FlowStep(
        title: _isEdit ? 'Looks right?' : 'Ready to promise?',
        builder: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormSummary(
              key: const ValueKey('promise_summary'),
              color: t.commit,
              text: [
                'I promise: ${_title.text.trim()}',
                if (_kind == PromiseKind.weekly) '$_target× a week',
                _length == null ? 'No end date' : 'for $_length days',
                if (_kind != PromiseKind.weekly) graceLabel,
                if (_nudge != null) 'nudge at ${_timeLabel(context, _nudge!)}',
              ].join(' · '),
            ),
            if (_why.text.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpace.s8),
              Text(
                'Why: ${_why.text.trim()}',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpace.s8),
              Text(
                _error!,
                style: AscentTextStyles.meta.copyWith(color: t.danger),
              ),
            ],
          ],
        ),
      ),
    ];
    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: StepFlow(
          title: _isEdit ? 'Edit promise' : 'Make a promise',
          color: t.commit,
          busy: _saving,
          finishLabel: _isEdit ? 'Save changes' : 'Make promise',
          onFinish: _save,
          steps: steps,
        ),
      ),
    );
  }
}

/// One kind of promise as a big tappable card.
class _KindCard extends StatelessWidget {
  const _KindCard({
    required this.kind,
    required this.selected,
    required this.onTap,
  });
  final PromiseKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final copy = promiseKindCopy(kind);
    final icon = switch (kind) {
      PromiseKind.daily => AppIcons.repeat,
      PromiseKind.avoid => AppIcons.block,
      PromiseKind.weekly => AppIcons.calendarMonth,
      PromiseKind.byTime => AppIcons.alarm,
    };
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('promise_kind_${kind.name}'),
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? t.commit.withValues(alpha: .1) : t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? t.commit : t.separator,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              IconTile(icon: icon, tint: t.commit),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      copy.title,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    Text(
                      copy.hint,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected) Icon(AppIcons.checkCircle, color: t.commit),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ready-made packs: tick a few promises and add them all at once.
/// Returns true when something was added.
Future<bool> showPromisePacks(BuildContext context) async =>
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => const _Packs()),
    ) ??
    false;

class _Packs extends ConsumerStatefulWidget {
  const _Packs();

  @override
  ConsumerState<_Packs> createState() => _PacksState();
}

class _PacksState extends ConsumerState<_Packs> {
  final _picked = <PromiseTemplate>{};
  bool _saving = false;

  Future<void> _add() async {
    if (_picked.isEmpty || _saving) return;
    setState(() => _saving = true);
    final service = ref.read(promiseServiceProvider);
    final ids = <String>[];
    for (final p in _picked) {
      ids.add(
        await service.create(title: p.title, kind: p.kind, target: p.target),
      );
    }
    HapticFeedback.lightImpact();
    if (!mounted) return;
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop(true);
    if (root.mounted) {
      AscentSnackBar.undo(
        root,
        message: ids.length == 1
            ? '1 promise made'
            : '${ids.length} promises made',
        onUndo: () async {
          for (final id in ids) {
            await service.delete(id);
          }
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = _picked.length;
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
              child: Row(
                children: [
                  AscentButton.icon(
                    icon: AppIcons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Promise packs',
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  Text(
                    'Tick the ones you want',
                    style: AscentTextStyles.greeting.copyWith(
                      color: t.label,
                      fontSize: 24,
                    ),
                  ),
                  for (final e in promisePacks.entries) ...[
                    const SizedBox(height: AppSpace.s20),
                    Text(
                      e.key.toUpperCase(),
                      style: AscentTextStyles.eyebrow.copyWith(color: t.commit),
                    ),
                    const SizedBox(height: AppSpace.s8),
                    Wrap(
                      spacing: AppSpace.s8,
                      runSpacing: AppSpace.s8,
                      children: [
                        for (final p in e.value)
                          AppChip(
                            key: ValueKey('pack_${p.title}'),
                            label: p.kind == PromiseKind.weekly
                                ? '${p.title} ${p.target}× a week'
                                : p.title,
                            icon: _picked.contains(p) ? AppIcons.check : null,
                            isSelected: _picked.contains(p),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(
                                () => _picked.contains(p)
                                    ? _picked.remove(p)
                                    : _picked.add(p),
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: AscentButton.primary(
                key: const ValueKey('pack_add'),
                label: n == 0
                    ? 'Tick a few to add'
                    : n == 1
                    ? 'Add 1 promise'
                    : 'Add $n promises',
                icon: AppIcons.add,
                expanded: true,
                loading: _saving,
                onPressed: n == 0 ? null : _add,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One promise in full: the hero (with today's answer), the numbers, every
/// day, the reason, and edit / release / delete.
class PromiseDetailSheet extends ConsumerWidget {
  const PromiseDetailSheet({super.key, required this.id});
  final String id;

  Future<void> _do(
    BuildContext context,
    WidgetRef ref,
    PromiseView v,
    String action,
  ) async {
    final service = ref.read(promiseServiceProvider);
    switch (action) {
      case 'edit':
        await showPromiseSheet(context, editing: v);
      case 'release':
        await service.release(v.id);
        if (context.mounted) {
          AscentSnackBar.undo(
            context,
            message: 'Promise released. It moves to Past.',
            onUndo: () => service.reopen(v.id),
          );
        }
      case 'renew':
        await service.renew(v.id);
        if (context.mounted) Navigator.of(context).pop();
      case 'reopen':
        await service.reopen(v.id);
      case 'delete':
        HapticFeedback.mediumImpact();
        final at = await service.delete(v.id);
        if (!context.mounted) return;
        final root = Navigator.of(context, rootNavigator: true).context;
        Navigator.of(context).pop();
        if (root.mounted) {
          AscentSnackBar.undo(
            root,
            message: 'Promise deleted',
            onUndo: () => service.restore(v.id, at),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final all = ref.watch(promisesProvider).value ?? const [];
    final v = all.where((p) => p.id == id).firstOrNull;
    if (v == null) return const SizedBox(height: 120);
    final status = switch (v.promise.status) {
      'done' => 'Finished',
      'released' => 'Released',
      _ => null,
    };
    final history = [...v.checkIns]..sort((a, b) => b.day.compareTo(a.day));
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s24, bottom: AppSpace.s8),
      child: Text(
        text.toUpperCase(),
        style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
      ),
    );
    return SingleChildScrollView(
      primary: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s8,
        AppSpace.s20,
        AppSpace.s24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AscentButton.ghost(
                key: const ValueKey('promise_detail_close'),
                label: 'Close',
                compact: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
              const Spacer(),
              if (status != null)
                Text(
                  status,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
            ],
          ),
          if (v.isActive || v.promise.status == 'done')
            PromiseHero(view: v, linkToDetail: false, calendarDays: null)
          else
            Text(
              v.title,
              style: AscentTextStyles.greeting.copyWith(
                color: t.label,
                fontSize: 24,
              ),
            ),
          heading('Every day'),
          PromiseCalendar(view: v),
          heading('Why it matters'),
          if ((v.promise.why ?? '').isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.commit.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '“${v.promise.why!}”',
                style: AscentTextStyles.row.copyWith(
                  color: t.label,
                  fontStyle: FontStyle.italic,
                ),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: AscentButton.secondary(
                key: const ValueKey('promise_add_why_detail'),
                label: 'Add why it matters',
                icon: AppIcons.add,
                compact: true,
                onPressed: () => showPromiseSheet(context, editing: v),
              ),
            ),
          if (history.isNotEmpty) ...[
            heading('History'),
            for (final c in history.take(30))
              Container(
                constraints: const BoxConstraints(minHeight: 44),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.lineFaint)),
                ),
                child: Row(
                  children: [
                    Icon(
                      c.result == 'kept'
                          ? AppIcons.checkCircle
                          : AppIcons.removeCircleOutline,
                      size: 20,
                      color: c.result == 'kept' ? t.success : t.labelTertiary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        DateFormat('EEEE, d MMM').format(c.day),
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                    ),
                    Text(
                      c.result == 'kept' ? 'Kept' : 'Not that day',
                      style: AscentTextStyles.meta.copyWith(
                        color: c.result == 'kept'
                            ? t.success
                            : t.labelSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpace.s24),
          // What you can do with it, as plain buttons.
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              AscentButton.secondary(
                key: const ValueKey('promise_edit'),
                label: 'Edit',
                icon: AppIcons.edit,
                compact: true,
                onPressed: () => showPromiseSheet(context, editing: v),
              ),
              if (v.isActive)
                AscentButton.secondary(
                  key: const ValueKey('promise_release'),
                  label: 'Release',
                  icon: AppIcons.flag,
                  compact: true,
                  onPressed: () => _do(context, ref, v, 'release'),
                )
              else ...[
                AscentButton.secondary(
                  label: 'Promise again',
                  icon: AppIcons.replay,
                  compact: true,
                  onPressed: () => _do(context, ref, v, 'renew'),
                ),
                AscentButton.secondary(
                  label: 'Continue it',
                  icon: AppIcons.playArrow,
                  compact: true,
                  onPressed: () => _do(context, ref, v, 'reopen'),
                ),
              ],
              AscentButton.destructive(
                key: const ValueKey('promise_delete'),
                label: 'Delete',
                compact: true,
                onPressed: () => _do(context, ref, v, 'delete'),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          Text(
            v.isActive
                ? 'Release ends it kindly and keeps its history in Past.'
                : 'Promise again starts a fresh run from today.',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
        ],
      ),
    );
  }
}
