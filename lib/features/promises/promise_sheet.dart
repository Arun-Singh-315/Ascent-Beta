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
import 'promise_copy.dart';
import 'widgets/promise_hero.dart';
import '../../app/theme/ascent_tokens.dart';
import 'widgets/promise_calendar.dart';

/// Opens the promise sheet: new when [editing] is null, else edit.
Future<void> showPromiseSheet(
  BuildContext context, {
  PromiseView? editing,
  String initial = '',
}) => showAscentSheet<void>(
  context: context,
  builder: (_) => PromiseSheet(editing: editing, initial: initial),
);

/// Opens one promise's detail: its days, numbers and actions.
Future<void> showPromiseDetail(BuildContext context, String id) =>
    showAscentSheet<void>(
      context: context,
      builder: (_) => PromiseDetailSheet(id: id),
    );

String _timeLabel(BuildContext context, int minute) => MaterialLocalizations.of(
  context,
).formatTimeOfDay(TimeOfDay(hour: minute ~/ 60, minute: minute % 60));

/// "I promise to ___ for 21 days." One field; everything else has a default.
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
  int? _length = 21;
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
    final t = await showTimePicker(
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
    final grace = (_length ?? 7) ~/ 7;
    final graceDays = grace < 1 ? 1 : grace;
    final title = _title.text.trim();
    Widget step(int n, String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s20, bottom: AppSpace.s8),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: t.commit, shape: BoxShape.circle),
            child: Text(
              '$n',
              style: AscentTextStyles.meta.copyWith(
                color: t.onAction,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
          ),
        ],
      ),
    );
    return SingleChildScrollView(
      primary: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s4,
        AppSpace.s16,
        AppSpace.s20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AscentButton.ghost(
                key: const ValueKey('promise_cancel'),
                label: 'Cancel',
                compact: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Text(
                  _isEdit ? 'Edit promise' : 'New promise',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.section.copyWith(color: t.label),
                ),
              ),
              const SizedBox(width: 72),
            ],
          ),
          step(1, 'What will you do every day?'),
          AppTextField(
            key: const ValueKey('promise_title'),
            controller: _title,
            autofocus: !_isEdit,
            hintText: 'e.g. Walk 20 minutes',
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
          ),
          if (!_isEdit && title.isEmpty) ...[
            const SizedBox(height: AppSpace.s8),
            Wrap(
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                for (final s in promiseStarters)
                  AppChip(
                    label: s,
                    icon: Icons.add_rounded,
                    onTap: () => setState(() {
                      _title.text = s;
                      _title.selection = TextSelection.collapsed(
                        offset: s.length,
                      );
                    }),
                  ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpace.s8),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
          step(2, 'For how long?'),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final l in promiseLengths)
                AppChip(
                  key: ValueKey('promise_length_${l ?? 0}'),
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
            style: AscentTextStyles.meta.copyWith(
              color: t.labelSecondary,
              fontSize: 14,
            ),
          ),
          step(3, 'Why does it matter to you? (optional)'),
          AppTextField(
            key: const ValueKey('promise_why'),
            controller: _why,
            hintText: 'e.g. I want calmer evenings',
            maxLines: 3,
            minLines: 1,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            'You will see this on hard days.',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
          step(4, 'Remind me to check in'),
          AscentSwitchRow(
            key: const ValueKey('promise_nudge'),
            title: 'Evening nudge',
            helper: _nudge == null
                ? 'Off. You can check in from Home any time.'
                : 'Every day at ${_timeLabel(context, _nudge!)}',
            value: _nudge != null,
            onChanged: _toggleNudge,
          ),
          if (_nudge != null)
            Align(
              alignment: Alignment.centerLeft,
              child: AscentButton.ghost(
                key: const ValueKey('promise_nudge_time'),
                label: 'Change time',
                compact: true,
                onPressed: _pickNudge,
              ),
            ),
          const SizedBox(height: AppSpace.s16),
          // What saving means, in one sentence.
          Container(
            key: const ValueKey('promise_summary'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.commit.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.commit.withValues(alpha: .2)),
            ),
            child: Text(
              title.isEmpty
                  ? 'Write your promise above to see how it will work.'
                  : 'Every evening${_length == null ? '' : ' for $_length days'}, '
                        'you will mark “$title” as kept or not. '
                        '$graceDays grace ${graceDays == 1 ? 'day covers' : 'days cover'} '
                        'off days, so one slip never breaks your streak.',
              style: AscentTextStyles.meta.copyWith(
                color: t.label,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            key: const ValueKey('promise_save'),
            label: _isEdit ? 'Save changes' : 'Make this promise',
            expanded: true,
            loading: _saving,
            onPressed: _save,
          ),
        ],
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
                icon: Icons.add_rounded,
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
                          ? Icons.check_circle_rounded
                          : Icons.remove_circle_outline_rounded,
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
                icon: Icons.edit_outlined,
                compact: true,
                onPressed: () => showPromiseSheet(context, editing: v),
              ),
              if (v.isActive)
                AscentButton.secondary(
                  key: const ValueKey('promise_release'),
                  label: 'Release',
                  icon: Icons.flag_outlined,
                  compact: true,
                  onPressed: () => _do(context, ref, v, 'release'),
                )
              else ...[
                AscentButton.secondary(
                  label: 'Promise again',
                  icon: Icons.replay_rounded,
                  compact: true,
                  onPressed: () => _do(context, ref, v, 'renew'),
                ),
                AscentButton.secondary(
                  label: 'Continue it',
                  icon: Icons.play_arrow_rounded,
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
