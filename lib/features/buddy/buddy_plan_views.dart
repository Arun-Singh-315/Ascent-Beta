import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_press_feedback.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/panel_origin.dart';
import 'buddy_look.dart';

/// Answers Buddy offers under its question; a tap sends one.
class BuddyQuickReplies extends StatelessWidget {
  const BuddyQuickReplies({
    super.key,
    required this.replies,
    required this.onPick,
  });
  final List<String> replies;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('buddy_replies'),
    padding: const EdgeInsets.only(top: 10),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final r in replies)
          AscentButton.tonal(
            key: ValueKey('buddy_reply_$r'),
            compact: true,
            label: r,
            onPressed: () {
              AscentHaptics.selectionClick();
              onPick(r);
            },
          ),
      ],
    ),
  );
}

/// The plan taking shape, pinned above the chat while Buddy is still
/// asking. Closed it is one line; open it lists the rows.
class BuddyDraftBar extends StatefulWidget {
  const BuddyDraftBar({super.key, required this.plan});
  final Map<String, dynamic> plan;

  @override
  State<BuddyDraftBar> createState() => _BuddyDraftBarState();
}

class _BuddyDraftBarState extends State<BuddyDraftBar> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = planItems(widget.plan);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: DecoratedBox(
        key: const ValueKey('buddy_draft'),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: _open,
              label: 'Draft plan, ${planSummary(widget.plan)}',
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey('buddy_draft_toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AscentHaptics.selectionClick();
                  setState(() => _open = !_open);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        _Pulse(color: t.label, still: reduce),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: 'Draft  ',
                                  style: AscentTextStyles.eyebrow.copyWith(
                                    color: t.labelSecondary,
                                  ),
                                ),
                                TextSpan(
                                  text: planSummary(widget.plan),
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.label,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        AnimatedRotation(
                          turns: _open ? .5 : 0,
                          duration: reduce
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          child: Icon(
                            AppIcons.expandMore,
                            size: 20,
                            color: t.labelTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _open
                  ? ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .35,
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        children: [for (final i in items) _PlanRow(item: i)],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small dot that breathes while the plan is still taking shape.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.color, required this.still});
  final Color color;
  final bool still;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.still) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    if (widget.still) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .35, end: 1.0).animate(_c),
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    ),
  );
}

/// One row of a plan: time, what, how long, and how it repeats.
class _PlanRow extends StatelessWidget {
  const _PlanRow({super.key, required this.item, this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reminder = item['kind'] == 'reminder';
    final days = repeatDays(item);
    final minutes = (item['minutes'] as num?)?.toInt();
    final title = item['title'] as String? ?? '';
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 32 : 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 70,
              child: Text(
                planTimeLabel(item['time'] as String?),
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                reminder
                    ? AppIcons.notificationsNone
                    : days.isNotEmpty
                    ? AppIcons.repeat
                    : AppIcons.checkCircleOutline,
                size: 16,
                color: reminder ? t.warning : t.label,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [title, if (minutes != null) '$minutes min'].join(' · '),
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                  if (days.isNotEmpty)
                    Text(
                      'Repeats ${repeatLabel(days)}',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (onTap != null)
              Icon(AppIcons.edit, size: 16, color: t.labelTertiary),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: 'Change $title',
      child: AscentPressFeedback(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: row,
        ),
      ),
    );
  }
}

/// A finished plan (or a re-plan) in the chat. Rows of a plan that isn't
/// added yet can be tapped to change; one button adds it all.
class BuddyPlanCard extends StatelessWidget {
  const BuddyPlanCard({
    super.key,
    required this.plan,
    required this.applied,
    required this.onApply,
    this.onChanged,
  });
  final Map<String, dynamic> plan;
  final bool applied;
  final VoidCallback onApply;

  /// The plan after the person changed or removed a row.
  final ValueChanged<Map<String, dynamic>>? onChanged;

  Future<void> _edit(
    BuildContext context,
    List<Map<String, dynamic>> items,
    int index,
    Rect? origin,
  ) async {
    final result = await showBuddyItemEditor(
      context,
      item: items[index],
      origin: origin,
    );
    if (result == null) return;
    final next = [...items];
    if (result.isEmpty) {
      next.removeAt(index);
    } else {
      next[index] = result;
    }
    onChanged?.call(withItems(plan, next));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final replan = plan['replan'] == true;
    final items = planItems(plan);
    final byDay = <String, List<int>>{};
    for (final (i, item) in items.indexed) {
      byDay.putIfAbsent(item['date'] as String? ?? '', () => []).add(i);
    }
    String dayLabel(String ymd) {
      final d = DateTime.tryParse(ymd);
      return d == null ? ymd : DateFormat('EEE d MMM').format(d);
    }

    final editable = !applied && !replan && onChanged != null;
    return Container(
      key: const ValueKey('buddy_plan'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            replan ? 'New times' : 'Plan ready',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            plan['title'] as String? ?? 'Your plan',
            style: AscentTextStyles.section.copyWith(color: t.label),
          ),
          Text(
            planSummary(plan),
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          for (final entry in byDay.entries) ...[
            if (byDay.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  dayLabel(entry.key),
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
            const SizedBox(height: 6),
            for (final i in entry.value) ...[
              Divider(height: 1, thickness: 1, color: t.separator),
              Builder(
                builder: (row) => _PlanRow(
                  key: ValueKey('buddy_plan_row_$i'),
                  item: items[i],
                  onTap: editable
                      ? () => _edit(context, items, i, panelOriginOf(row))
                      : null,
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          if (applied)
            Row(
              children: [
                Icon(AppIcons.checkCircle, size: 18, color: t.success),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    replan ? 'Moved to the new times' : 'Added to your day',
                    style: AscentTextStyles.meta.copyWith(color: t.success),
                  ),
                ),
              ],
            )
          else ...[
            AscentButton.primary(
              key: const ValueKey('buddy_apply'),
              label: replan ? 'Move them' : 'Add to my day',
              icon: AppIcons.check,
              expanded: true,
              onPressed: items.isEmpty ? null : onApply,
            ),
            if (editable)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Tap any row to change it',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Change one row: what it is, when, and how long. Returns the changed
/// item, an empty map when it was removed, or null when cancelled.
Future<Map<String, dynamic>?> showBuddyItemEditor(
  BuildContext context, {
  required Map<String, dynamic> item,
  Rect? origin,
}) => showAscentSheet<Map<String, dynamic>>(
  context: context,
  origin: origin,
  builder: (_) => BuddyLook(backdrop: false, child: _ItemEditor(item: item)),
);

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({required this.item});
  final Map<String, dynamic> item;

  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final _title = TextEditingController(
    text: widget.item['title'] as String? ?? '',
  );
  late String? _time = widget.item['time'] as String?;
  late int? _minutes = (widget.item['minutes'] as num?)?.toInt();

  static const _lengths = [15, 30, 45, 60, 90];

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final hm = parseHm(_time) ?? (TimeOfDay.now().hour, 0);
    final picked = await showAscentTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hm.$1, minute: hm.$2),
    );
    if (picked != null && mounted) {
      setState(() => _time = formatHm(picked.hour, picked.minute));
    }
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    AscentHaptics.lightImpact();
    final next = {...widget.item, 'title': title, 'time': ?_time}
      ..remove('minutes');
    if (_minutes != null) next['minutes'] = _minutes;
    Navigator.of(context).pop(next);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reminder = widget.item['kind'] == 'reminder';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AscentButton.ghost(
                key: const ValueKey('buddy_edit_cancel'),
                compact: true,
                label: 'Cancel',
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Text(
                  'Change',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
              AscentButton.ghost(
                key: const ValueKey('buddy_edit_save'),
                compact: true,
                label: 'Save',
                onPressed: _save,
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppTextField(
            key: const ValueKey('buddy_edit_title'),
            controller: _title,
            labelText: 'What',
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Text('When', style: AscentTextStyles.label.copyWith(color: t.label)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.tonal(
              key: const ValueKey('buddy_edit_time'),
              compact: true,
              icon: AppIcons.schedule,
              label: planTimeLabel(_time),
              onPressed: _pickTime,
            ),
          ),
          if (!reminder) ...[
            const SizedBox(height: 16),
            Text(
              'How long',
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _lengths)
                  m == _minutes
                      ? AscentButton.primary(
                          key: ValueKey('buddy_edit_len_$m'),
                          compact: true,
                          label: '$m min',
                          onPressed: () => setState(() => _minutes = null),
                        )
                      : AscentButton.tonal(
                          key: ValueKey('buddy_edit_len_$m'),
                          compact: true,
                          label: '$m min',
                          onPressed: () {
                            AscentHaptics.selectionClick();
                            setState(() => _minutes = m);
                          },
                        ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          AscentButton.destructive(
            key: const ValueKey('buddy_edit_remove'),
            label: 'Remove from plan',
            icon: AppIcons.deleteOutline,
            onPressed: () {
              AscentHaptics.mediumImpact();
              Navigator.of(context).pop(<String, dynamic>{});
            },
          ),
        ],
      ),
    );
  }
}
