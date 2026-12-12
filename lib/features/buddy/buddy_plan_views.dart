import '../../shared/widgets/ascent_tick.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/buddy/plan_checks.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_dismissible.dart';
import '../../shared/widgets/swipe_hint.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_press_feedback.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_switch_row.dart';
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

  /// An icon for the answers that change the plan, so they read as tools.
  static IconData? iconFor(String r) => switch (r) {
    planTweakLater => AppIcons.schedule,
    planTweakBreak => AppIcons.coffee,
    planTweakLighter => AppIcons.removeCircleOutline,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('buddy_replies'),
    padding: const EdgeInsets.only(top: 10),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final r in replies)
          // Outlined: see-through inside, a clear border so each answer
          // reads as a chip you can tap, never loose text.
          AscentButton.outlined(
            key: ValueKey('buddy_reply_$r'),
            compact: true,
            icon: iconFor(r),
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
  const _PlanRow({
    super.key,
    required this.item,
    this.onTap,
    this.was,
    this.morph,
    this.struck = false,
  });
  final Map<String, dynamic> item;
  final VoidCallback? onTap;

  /// The time it had before this version, fading out beside the new one.
  final String? was;
  final Animation<double>? morph;

  /// A row that was removed, drawn crossed out while it folds away.
  final bool struck;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reminder = item['kind'] == 'reminder';
    final days = repeatDays(item);
    final minutes = (item['minutes'] as num?)?.toInt();
    final title = item['title'] as String? ?? '';
    final until = planUntilLabel(item);
    final detail = [
      if (minutes != null) planLengthLabel(minutes),
      ?until,
      if (days.isNotEmpty) 'repeats ${repeatLabel(days)}',
      if (reminder) 'reminder',
    ];
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 32 : 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 70,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    planTimeLabel(item['time'] as String?),
                    style: AscentTextStyles.meta.copyWith(
                      color: was != null ? t.label : t.labelTertiary,
                      fontWeight: was != null ? FontWeight.w600 : null,
                    ),
                  ),
                  if (was != null && morph != null)
                    FadeTransition(
                      opacity: ReverseAnimation(morph!),
                      child: Text(
                        planTimeLabel(was),
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                ],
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
                    title,
                    style: AscentTextStyles.row.copyWith(
                      color: struck ? t.labelTertiary : t.label,
                      decoration: struck ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail.join(' · '),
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

/// The living plan: the newest version of what you and Buddy are shaping.
/// When a new version arrives, or you change a row, it morphs rather than
/// starting over: new rows slide in, changed rows glow (with the old time
/// fading out), removed rows fold away. Rows can be tapped to change or
/// swiped away. One button adds it all. Re-plans use the same card.
class BuddyPlanCard extends StatefulWidget {
  const BuddyPlanCard({
    super.key,
    required this.plan,
    required this.applied,
    required this.onApply,
    this.onChanged,
    this.previous,
    this.version,
    this.onSeeDay,
  });

  /// After adding: opens the day it landed in.
  final VoidCallback? onSeeDay;
  final Map<String, dynamic> plan;
  final bool applied;
  final VoidCallback onApply;

  /// The plan after the person changed or removed a row.
  final ValueChanged<Map<String, dynamic>>? onChanged;

  /// The version before this one, to morph from on first show.
  final Map<String, dynamic>? previous;

  /// 1, 2, 3… shown in the header when there have been changes.
  final int? version;

  @override
  State<BuddyPlanCard> createState() => _BuddyPlanCardState();
}

class _BuddyPlanCardState extends State<BuddyPlanCard>
    with SingleTickerProviderStateMixin {
  late final _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
    value: 1,
  );

  /// The previous version's rows by key, while morphing from it.
  Map<String, Map<String, dynamic>> _before = const {};

  static String _key(Map<String, dynamic> i) =>
      (i['title'] as String? ?? '').trim().toLowerCase();

  void _morphFrom(Map<String, dynamic>? previous) {
    if (previous == null) return;
    _before = {for (final i in planItems(previous)) _key(i): i};
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _morph.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_before.isEmpty && widget.previous != null && _morph.value == 1) {
      _morphFrom(widget.previous);
    }
  }

  @override
  void didUpdateWidget(BuddyPlanCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.plan, widget.plan) &&
        jsonish(old.plan) != jsonish(widget.plan)) {
      _morphFrom(old.plan);
    }
  }

  static String jsonish(Map<String, dynamic> p) => planItems(p).toString();

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  Future<void> _edit(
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
    final title = items[index]['title'];
    if (result.isEmpty) {
      _remove(items, index);
      return;
    }
    final next = [...items]..[index] = result;
    widget.onChanged?.call({
      ...withItems(widget.plan, next),
      'change': 'You changed $title',
    });
  }

  void _remove(List<Map<String, dynamic>> items, int index) {
    final title = items[index]['title'];
    final next = [...items]..removeAt(index);
    widget.onChanged?.call({
      ...withItems(widget.plan, next),
      'change': 'You removed $title',
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final plan = widget.plan;
    final replan = plan['replan'] == true;
    final items = planItems(plan);
    final keys = {for (final i in items) _key(i)};
    final removed = [
      for (final e in _before.entries)
        if (!keys.contains(e.key)) e.value,
    ];
    final editable = !widget.applied && !replan && widget.onChanged != null;
    final change = plan['change'] as String?;
    final byDay = <String, List<int>>{};
    for (final (i, item) in items.indexed) {
      byDay.putIfAbsent(item['date'] as String? ?? '', () => []).add(i);
    }
    String dayLabel(String ymd) {
      final d = DateTime.tryParse(ymd);
      return d == null ? ymd : DateFormat('EEE d MMM').format(d);
    }

    var fresh = 0;
    Widget row(int i) {
      final item = items[i];
      final was = _before[_key(item)];
      final isNew = _before.isNotEmpty && was == null;
      final moved =
          was != null &&
          (was['time'] != item['time'] || was['minutes'] != item['minutes']);
      Widget child = Builder(
        builder: (rowContext) => _PlanRow(
          key: ValueKey('buddy_plan_row_$i'),
          item: item,
          was: moved && was['time'] != item['time']
              ? was['time'] as String?
              : null,
          morph: _morph,
          onTap: editable
              ? () => _edit(items, i, panelOriginOf(rowContext))
              : null,
        ),
      );
      if (moved) {
        child = AnimatedBuilder(
          animation: _morph,
          builder: (context, c) => DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(
                t.actionTint,
                t.actionTint.withValues(alpha: 0),
                Curves.easeIn.transform(_morph.value),
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: c,
          ),
          child: child,
        );
      }
      if (isNew) {
        final start = (fresh++ * .04).clamp(0.0, .3);
        final curve = CurvedAnimation(
          parent: _morph,
          curve: Interval(start, start + .35, curve: Curves.easeOutCubic),
        );
        child = FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(.06, 0),
              end: Offset.zero,
            ).animate(curve),
            child: child,
          ),
        );
      }
      if (editable) {
        child = AscentDismissible(
          key: ValueKey('buddy_plan_swipe_${_key(item)}'),
          direction: DismissDirection.endToStart,
          // One direction only: Flutter draws `background` for it.
          background: SwipeHint(
            leading: false,
            color: t.danger,
            icon: AppIcons.deleteOutline,
            label: 'Remove',
          ),
          onDismissed: (_) => _remove(items, i),
          child: child,
        );
      }
      return child;
    }

    return Container(
      key: const ValueKey('buddy_plan'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.separator),
      ),
      child: AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    replan
                        ? 'New times'
                        : widget.version != null && widget.version! > 1
                        ? 'Plan · v${widget.version}'
                        : 'Plan ready',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ),
                if (change != null && widget.version != null)
                  Flexible(
                    child: Text(
                      change,
                      key: const ValueKey('buddy_plan_change'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                  ),
              ],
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
            if (!widget.applied && !replan)
              BuddyPlanBrief(
                plan: plan,
                onFix: editable
                    ? (fixed) {
                        AscentHaptics.lightImpact();
                        widget.onChanged!(fixed);
                      }
                    : null,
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
                row(i),
              ],
            ],
            // What was taken out, folding away.
            for (final gone in removed)
              SizeTransition(
                key: ValueKey('buddy_plan_gone_${_key(gone)}'),
                sizeFactor: ReverseAnimation(
                  CurvedAnimation(
                    parent: _morph,
                    curve: const Interval(.15, .45, curve: Curves.easeIn),
                  ),
                ),
                child: FadeTransition(
                  opacity: ReverseAnimation(
                    CurvedAnimation(
                      parent: _morph,
                      curve: const Interval(0, .3),
                    ),
                  ),
                  child: _PlanRow(item: gone, struck: true),
                ),
              ),
            const SizedBox(height: 14),
            if (widget.applied)
              Row(
                children: [
                  TweenAnimationBuilder<double>(
                    key: const ValueKey('buddy_added'),
                    tween: Tween(begin: .4, end: 1),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 420),
                    curve: Curves.easeOutBack,
                    builder: (context, v, c) =>
                        Transform.scale(scale: v, child: c),
                    child: Icon(
                      AppIcons.checkCircle,
                      size: 20,
                      color: t.success,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      replan ? 'Moved to the new times' : 'Added to your day',
                      style: AscentTextStyles.meta.copyWith(color: t.success),
                    ),
                  ),
                  if (widget.onSeeDay != null && !replan)
                    AscentButton.ghost(
                      key: const ValueKey('buddy_see_day'),
                      compact: true,
                      label: 'See it in Things',
                      onPressed: widget.onSeeDay,
                    ),
                ],
              )
            else ...[
              AscentButton.primary(
                key: const ValueKey('buddy_apply'),
                label: replan ? 'Move them' : 'Add to my day',
                expanded: true,
                onPressed: items.isEmpty ? null : widget.onApply,
              ),
              if (editable)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Tap a row to change it, swipe to remove, or just tell me',
                    textAlign: TextAlign.center,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// An earlier version of the plan, kept small in the chat. Tap to look at
/// it again and, if you liked it better, go back to it.
class BuddyPlanPill extends StatelessWidget {
  const BuddyPlanPill({
    super.key,
    required this.plan,
    required this.version,
    this.onRestore,
  });
  final Map<String, dynamic> plan;
  final int version;
  final VoidCallback? onRestore;

  Future<void> _open(BuildContext context, Rect? origin) async {
    final restore = await showAscentSheet<bool>(
      context: context,
      origin: origin,
      builder: (_) => BuddyLook(
        backdrop: false,
        child: Builder(
          builder: (context) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AscentButton.ghost(
                      compact: true,
                      label: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        'Version $version',
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.label.copyWith(
                          color: context.tokens.label,
                        ),
                      ),
                    ),
                    const SizedBox(width: 64),
                  ],
                ),
                for (final i in planItems(plan)) _PlanRow(item: i),
                if (onRestore != null) ...[
                  const SizedBox(height: 12),
                  AscentButton.tonal(
                    key: const ValueKey('buddy_plan_restore'),
                    label: 'Go back to this one',
                    icon: AppIcons.undo,
                    expanded: true,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (restore == true) onRestore?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final change = plan['change'] as String?;
    return Builder(
      builder: (pill) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            label: 'Plan version $version. Open',
            excludeSemantics: true,
            child: AscentPressFeedback(
              child: GestureDetector(
                key: ValueKey('buddy_plan_pill_$version'),
                onTap: () => _open(context, panelOriginOf(pill)),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.separator),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        AppIcons.eventNote,
                        size: 16,
                        color: t.labelSecondary,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          [
                            'v$version',
                            change ?? planSummary(plan),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Change one row: what it is, when, and how long. Returns the changed
/// item, an empty map when it was removed, or null when cancelled.
///
/// For a step already in the day: [isNew] adds one instead of changing it,
/// an item with a `remind` flag shows its heads-up switch, and [onOpen]
/// offers the way to it in Things.
Future<Map<String, dynamic>?> showBuddyItemEditor(
  BuildContext context, {
  required Map<String, dynamic> item,
  Rect? origin,
  bool isNew = false,
  VoidCallback? onOpen,
}) => showAscentSheet<Map<String, dynamic>>(
  context: context,
  origin: origin,
  builder: (_) {
    final editor = _ItemEditor(item: item, isNew: isNew, onOpen: onOpen);
    // Buddy's own look belongs to its chat; a saved plan is a plain page.
    return item.containsKey('remind')
        ? editor
        : BuddyLook(backdrop: false, child: editor);
  },
);

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({required this.item, this.isNew = false, this.onOpen});
  final Map<String, dynamic> item;
  final bool isNew;
  final VoidCallback? onOpen;

  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final _title = TextEditingController(
    text: widget.item['title'] as String? ?? '',
  );
  late String? _time = widget.item['time'] as String?;
  late int? _minutes = (widget.item['minutes'] as num?)?.toInt();
  late bool? _remind = widget.item['remind'] as bool?;
  late bool? _fixed = widget.item['fixed'] as bool?;
  late bool? _nice = widget.item['nice'] as bool?;

  /// The usual lengths, plus this step's own when it's another one.
  late final _lengths = {15, 30, 45, 60, 90, ?_minutes}.toList()..sort();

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
    final next = {
      ...widget.item,
      'title': title,
      'time': ?_time,
      'remind': ?_remind,
      'fixed': ?_fixed,
      'nice': ?_nice,
    }..remove('minutes');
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
                  widget.isNew ? 'New step' : 'Change',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
              AscentButton.ghost(
                key: const ValueKey('buddy_edit_save'),
                compact: true,
                label: widget.isNew ? 'Add' : 'Save',
                onPressed: _save,
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppTextField(
            key: const ValueKey('buddy_edit_title'),
            controller: _title,
            labelText: 'What',
            hintText: 'e.g. Read 20 pages',
            autofocus: widget.isNew,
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
          if (_remind case final remind?) ...[
            const SizedBox(height: 12),
            AscentSwitchRow(
              key: const ValueKey('buddy_edit_remind'),
              title: 'Remind me before it',
              value: remind,
              onChanged: (v) => setState(() => _remind = v),
            ),
          ],
          if (_fixed case final fixed?)
            AscentSwitchRow(
              key: const ValueKey('buddy_edit_fixed'),
              title: 'Keep this time',
              helper: 'Stays put when the rest of the plan moves',
              value: fixed,
              onChanged: (v) => setState(() => _fixed = v),
            ),
          if (_nice case final nice?)
            AscentSwitchRow(
              key: const ValueKey('buddy_edit_nice'),
              title: 'Nice to have',
              helper: 'The first to go when the day is short',
              value: nice,
              onChanged: (v) => setState(() => _nice = v),
            ),
          if (widget.onOpen != null) ...[
            const SizedBox(height: 8),
            AscentButton.tonal(
              key: const ValueKey('buddy_edit_open'),
              label: 'See it in Things',
              icon: AppIcons.checklist,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onOpen!();
              },
            ),
          ],
          if (!widget.isNew) ...[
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
        ],
      ),
    );
  }
}

/// How planning with Buddy works, in three short steps. Shown before the
/// first plan so nobody has to guess.
class BuddyHowItWorks extends StatelessWidget {
  const BuddyHowItWorks({super.key});

  static const steps = [
    ('Tell me what has to happen', 'Like “gym 45m, call mom at 7”.'),
    (
      'I fit it into your free time',
      'Change anything: tap a row, swipe it away, or just tell me.',
    ),
    (
      'Add it to your day',
      'It lands in Things and I nudge you 10 min before each step.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      key: const ValueKey('buddy_how'),
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'HOW PLANNING WORKS',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 10),
          for (final (i, (title, line)) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _StepDot(n: i + 1, state: _Step.todo),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        Text(
                          line,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum _Step { done, now, todo }

class _StepDot extends StatelessWidget {
  const _StepDot({required this.n, required this.state});
  final int n;
  final _Step state;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (state == _Step.done) return const AscentTick(done: true, size: 24);
    final fill = switch (state) {
      _Step.done => t.success,
      _Step.now => t.actionFill,
      _Step.todo => t.surface,
    };
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: state == _Step.todo ? t.labelTertiary : fill),
      ),
      child: Text(
        '$n',
        style: AscentTextStyles.meta.copyWith(
          color: state == _Step.now ? t.onAction : t.labelSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Where you are while planning: Tell me → Shape it → Add it, with one line
/// saying exactly what to do now. Pinned above the chat.
class BuddyPlanSteps extends StatelessWidget {
  const BuddyPlanSteps({super.key, required this.step});

  /// 0 telling, 1 shaping, 2 added.
  final int step;

  static const labels = ['Tell me', 'Shape it', 'Add it'];
  static const hints = [
    'Type what has to happen, like “gym 45m, call mom at 7”.',
    'Tap a row to change it, swipe to drop it, or tell me. Then Add to my day.',
    'It’s in your day. I’ll nudge you 10 min before each step.',
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = MediaQuery.disableAnimationsOf(context);
    _Step state(int i) => i < step || step == 2
        ? _Step.done
        : i == step
        ? _Step.now
        : _Step.todo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        key: const ValueKey('buddy_steps'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: 'Step ${step.clamp(0, 2) + 1} of 3, ${labels[step]}',
              excludeSemantics: true,
              child: Row(
                children: [
                  for (final (i, label) in labels.indexed) ...[
                    if (i > 0)
                      Expanded(
                        child: AnimatedContainer(
                          duration: reduce
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          height: 2,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: i <= step ? t.success : t.separator,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    _StepDot(n: i + 1, state: state(i)),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 3,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: state(i) == _Step.todo
                              ? t.labelTertiary
                              : t.label,
                          fontWeight: i == step ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            AnimatedSwitcher(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              child: Text(
                hints[step],
                key: ValueKey('buddy_step_hint_$step'),
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// After a plan is added: what just happened and what you can do next, so
/// the conversation never ends at a dead end.
class BuddyAfterAdd extends StatelessWidget {
  const BuddyAfterAdd({
    super.key,
    required this.onSeeDay,
    required this.onPlanTomorrow,
    this.onSeePlan,
    required this.onNewPlan,
    required this.onHome,
  });

  /// Opens the plan's own page, where it can be seen and changed any time.
  final VoidCallback? onSeePlan;
  final VoidCallback onSeeDay;
  final VoidCallback onPlanTomorrow;
  final VoidCallback onNewPlan;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: c),
      ),
      child: Container(
        key: const ValueKey('buddy_after_add'),
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.success.withValues(alpha: .6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(AppIcons.checkCircle, size: 22, color: t.success),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'You’re all set',
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'It’s in your day and kept in Your plans, where you can see all '
              'of it and change anything. I’ll nudge you 10 min before each '
              'step, where you can start it, push it 15 min or skip it.',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 14),
            Text(
              'WHAT NEXT?',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onSeePlan != null)
                  AscentButton.primary(
                    key: const ValueKey('buddy_next_plan'),
                    compact: true,
                    icon: AppIcons.eventNote,
                    label: 'See the plan',
                    onPressed: onSeePlan,
                  ),
                AscentButton.outlined(
                  key: const ValueKey('buddy_next_see'),
                  compact: true,
                  icon: AppIcons.checklist,
                  label: 'See it in Things',
                  onPressed: onSeeDay,
                ),
                AscentButton.outlined(
                  key: const ValueKey('buddy_next_tomorrow'),
                  compact: true,
                  icon: AppIcons.calendarToday,
                  label: 'Plan tomorrow',
                  onPressed: onPlanTomorrow,
                ),
                AscentButton.outlined(
                  key: const ValueKey('buddy_next_new'),
                  compact: true,
                  icon: AppIcons.add,
                  label: 'Start a new plan',
                  onPressed: onNewPlan,
                ),
                AscentButton.outlined(
                  key: const ValueKey('buddy_next_home'),
                  compact: true,
                  icon: AppIcons.home,
                  label: 'Back to Home',
                  onPressed: onHome,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The plan at a glance, like a coach's brief: how much time it takes, the
/// window it fills and how full that is, a timeline of the blocks, and
/// Buddy's checks (overlaps, long stretches, wind-down, already late), each
/// problem with a one-tap fix.
class BuddyPlanBrief extends StatelessWidget {
  const BuddyPlanBrief({super.key, required this.plan, this.onFix, this.now});
  final Map<String, dynamic> plan;

  /// Applies a fix to the plan; null when the plan can't be changed here.
  final ValueChanged<Map<String, dynamic>>? onFix;

  /// For tests; the clock otherwise.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final at = now ?? DateTime.now();
    final rows = timedRows(plan);
    if (rows.isEmpty) return const SizedBox.shrink();
    final (busy, window) = planLoad(plan);
    final start = rows.first.$2;
    final end = rows.map((r) => r.$3).reduce((a, b) => a.isAfter(b) ? a : b);
    String hm(DateTime d) => DateFormat('h:mm a').format(d).toLowerCase();
    final full = window == 0 ? 0 : (busy * 100 / window).round().clamp(0, 100);
    final checks = planChecks(plan, at);

    Widget stat(String value, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: AscentTextStyles.value.copyWith(color: t.label)),
        Text(
          label.toUpperCase(),
          style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
        ),
      ],
    );

    return Padding(
      key: const ValueKey('buddy_brief'),
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 24,
              runSpacing: 10,
              children: [
                for (final (v, l) in [
                  (planLengthLabel(busy), 'Planned'),
                  ('$full%', 'Full'),
                  (hm(end), 'Ends'),
                ])
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth),
                    child: stat(v, l),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PlanTimeline(rows: rows, start: start, end: end),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                hm(start),
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
              const Spacer(),
              Text(
                hm(end),
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
            ],
          ),
          if (checks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '${checks.where((c) => c.level == CheckLevel.warn).isEmpty ? 'LOOKS GOOD' : 'WORTH A LOOK'} · BUDDY’S CHECKS',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 4),
            for (final c in checks)
              _CheckRow(check: c, plan: plan, now: at, onFix: onFix),
          ],
        ],
      ),
    );
  }
}

/// The plan as blocks on one line, sized by how long each takes, with the
/// free gaps between them showing through.
class PlanTimeline extends StatelessWidget {
  const PlanTimeline({
    super.key,
    required this.rows,
    required this.start,
    required this.end,
  });
  final List<(Map<String, dynamic>, DateTime, DateTime)> rows;
  final DateTime start, end;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final total = end.difference(start).inMinutes.clamp(1, 100000);
    return Semantics(
      label: 'Timeline of ${rows.length} blocks',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) => Container(
          height: 14,
          decoration: BoxDecoration(
            color: t.recessed,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: t.separator),
          ),
          child: Stack(
            children: [
              for (final (n, (i, s, e)) in rows.indexed)
                Positioned(
                  left: box.maxWidth * s.difference(start).inMinutes / total,
                  width: (box.maxWidth * e.difference(s).inMinutes / total - 2)
                      .clamp(2, box.maxWidth),
                  top: 2,
                  bottom: 2,
                  child: Container(
                    decoration: BoxDecoration(
                      color:
                          (i['title'] as String).toLowerCase().contains('break')
                          ? t.success
                          : i['kind'] == 'reminder'
                          ? t.warning
                          // Neighbours alternate shade, so blocks read apart.
                          : t.action.withValues(alpha: n.isEven ? 1 : .55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.check,
    required this.plan,
    required this.now,
    this.onFix,
  });
  final PlanCheck check;
  final Map<String, dynamic> plan;
  final DateTime now;
  final ValueChanged<Map<String, dynamic>>? onFix;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final warn = check.level == CheckLevel.warn;
    final fixed = warn && check.fix != null && onFix != null
        ? planFixed(plan, check.fix!, now)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              warn ? AppIcons.warningAmber : AppIcons.checkCircle,
              size: 18,
              color: warn ? t.warning : t.success,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  check.text,
                  style: AscentTextStyles.meta.copyWith(
                    color: warn ? t.label : t.labelSecondary,
                    fontWeight: warn ? FontWeight.w500 : null,
                  ),
                ),
                if (fixed != null) ...[
                  const SizedBox(height: 6),
                  AscentButton.outlined(
                    key: ValueKey('buddy_fix_${check.fix!.name}'),
                    compact: true,
                    icon: AppIcons.autoAwesome,
                    label: check.fixLabel ?? 'Fix',
                    onPressed: () => onFix!(fixed),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
