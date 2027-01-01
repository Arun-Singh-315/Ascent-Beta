import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan_writer.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
import '../../core/buddy/plan_days.dart';
import '../../core/buddy/plan_pad.dart';
import '../../core/planning/day_scheduler.dart';
import '../../core/planning/day_scheduler_provider.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/voice_mic_button.dart';
import 'your_plans_screen.dart';

/// Where a new plan is written.
const planPadRoute = '$yourPlansRoute/new';

/// A new plan for tomorrow.
const planPadTomorrowRoute = '$yourPlansRoute/new?day=tomorrow';

/// Where plan [id] is changed: the same pad, filled in.
String planPadEditRoute(String id) =>
    Uri(path: '$yourPlansRoute/edit', queryParameters: {'id': id}).toString();

/// Opens the plan pad for what someone asked ("plan tomorrow" opens it
/// for tomorrow).
void openPlanPad(BuildContext context, [String said = '']) => context.push(
  RegExp(r'\btomorrow\b', caseSensitive: false).hasMatch(said)
      ? planPadTomorrowRoute
      : planPadRoute,
);

/// A new plan left half-written, kept until it's added or thrown away.
const planDraftKey = 'plan_pad_draft_v1';

/// The half-written plan, if any; Plans watches it to offer "Continue".
class PlanDraft extends Notifier<String?> {
  @override
  String? build() =>
      ref.watch(sharedPreferencesProvider).getString(planDraftKey);

  Future<void> save(String draft) async {
    await ref.read(sharedPreferencesProvider).setString(planDraftKey, draft);
    state = draft;
  }

  Future<void> clear() async {
    await ref.read(sharedPreferencesProvider).remove(planDraftKey);
    state = null;
  }
}

final planDraftProvider = NotifierProvider<PlanDraft, String?>(PlanDraft.new);

/// The plan pad: a plan written like a list on paper. One line per thing;
/// tap a line's time, words or length to change them in place, swipe it
/// away, hold and drag it to reorder, type at the bottom to add. Nothing
/// else on the screen. The same pad makes a plan and changes one, and
/// Done comes back to where you were.
class PlanPadScreen extends ConsumerStatefulWidget {
  const PlanPadScreen({
    super.key,
    this.planId,
    this.tomorrow = false,
    this.clock,
  });

  /// A new plan for tomorrow rather than today.
  final bool tomorrow;

  /// The plan to change; null writes a new one.
  final String? planId;

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  ConsumerState<PlanPadScreen> createState() => _PlanPadScreenState();
}

class _PlanPadScreenState extends ConsumerState<PlanPadScreen> {
  DateTime get _now => widget.clock ?? DateTime.now();
  final _name = TextEditingController();
  final _next = TextEditingController();
  final _nextFocus = FocusNode();
  late DateTime _day = DateTime(
    _now.year,
    _now.month,
    _now.day + (widget.tomorrow ? 1 : 0),
  );
  var _lines = <PadLine>[];
  String? _start;

  /// What was there when the pad opened, to know if anything changed.
  String _opened = '';
  bool _loading = true, _saving = false;

  /// The line whose words are being changed, and its field.
  int? _editing;
  final _edit = TextEditingController();

  bool get _isNew => widget.planId == null;
  String get _snapshot => jsonEncode({
    'n': _name.text.trim(),
    'd': ymdOf(_day),
    'l': [for (final l in _lines) l.toJson()],
  });
  bool get _changed => _snapshot != _opened || _next.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _name.dispose();
    _next.dispose();
    _nextFocus.dispose();
    _edit.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_isNew) {
      final draft = ref.read(planDraftProvider);
      if (draft != null) {
        try {
          final m = jsonDecode(draft) as Map;
          _name.text = '${m['n'] ?? ''}';
          _day = DateTime.tryParse('${m['d']}') ?? _day;
          _lines = [
            for (final l in (m['l'] as List? ?? const []))
              if (l is Map) PadLine.fromJson(l),
          ];
        } catch (_) {}
      }
      _opened = _isNew && draft != null ? '' : _snapshot;
      if (draft == null) _opened = _snapshot;
    } else {
      final page = await ref.read(buddyPlansProvider).page(widget.planId!);
      if (page != null) {
        _name.text = page.title;
        _day = page.day;
        _lines = [
          for (final s in page.live.steps)
            if (s.taskId != null)
              PadLine(
                s.title,
                time: s.at == null
                    ? null
                    : '${s.at!.hour.toString().padLeft(2, '0')}:${s.at!.minute.toString().padLeft(2, '0')}',
                minutes: s.minutes,
                taskId: s.taskId,
              ),
        ];
      }
      _opened = _snapshot;
    }
    _start = padStart(_day, _now);
    if (mounted) setState(() => _loading = false);
  }

  // -- Changing lines ---------------------------------------------------------

  void _set(void Function() change) {
    AscentHaptics.selectionClick();
    setState(change);
  }

  void _addTyped() {
    final line = padLineFrom(_next.text, _now);
    if (line == null) return;
    AscentHaptics.lightImpact();
    setState(() {
      _lines = [..._lines, line];
      _next.clear();
    });
    _nextFocus.requestFocus();
  }

  void _remove(int i) {
    final gone = _lines[i];
    setState(() => _lines = [..._lines]..removeAt(i));
    AscentSnackBar.undo(
      context,
      message: 'Removed “${gone.title}”',
      onUndo: () {
        if (!mounted) return;
        setState(
          () => _lines = [..._lines]..insert(i.clamp(0, _lines.length), gone),
        );
      },
    );
  }

  Future<void> _pickTime(int i, DateTime shown) async {
    final picked = await showAscentTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: shown.hour, minute: shown.minute),
      helpText: 'When does “${_lines[i].title}” start?',
    );
    if (picked == null || !mounted) return;
    _set(() {
      _lines = [..._lines];
      _lines[i] = _lines[i].copyWith(
        time:
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
      );
    });
  }

  Future<void> _pickLength(int i) async {
    final now = _lines[i].minutes;
    final pick = await showAscentActionMenu<int>(
      context: context,
      title: 'How long is “${_lines[i].title}”?',
      actions: [
        for (final m in const [10, 15, 20, 30, 45, 60, 90, 120])
          AscentAction(
            m,
            m < 60
                ? '$m min'
                : (m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min'),
            m == now ? AppIcons.check : AppIcons.schedule,
          ),
        const AscentAction(0, 'No set length', AppIcons.close),
      ],
    );
    if (pick == null || !mounted) return;
    _set(() {
      _lines = [..._lines];
      _lines[i] = pick == 0
          ? _lines[i].copyWith(clearMinutes: true)
          : _lines[i].copyWith(minutes: pick);
    });
  }

  void _startEditing(int i) {
    setState(() {
      _editing = i;
      _edit.text = _lines[i].title;
    });
  }

  void _finishEditing() {
    final i = _editing;
    if (i == null) return;
    final text = _edit.text.trim();
    setState(() {
      _editing = null;
      if (text.isEmpty) return;
      _lines = [..._lines];
      _lines[i] = _lines[i].copyWith(title: text);
    });
  }

  Future<void> _pickDay() async {
    final today = DateTime(_now.year, _now.month, _now.day);
    final day = await showAscentDatePicker(
      context: context,
      initialDate: _day.isBefore(today) ? today : _day,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: 'Which day is this plan for?',
    );
    if (day == null || !mounted) return;
    _set(() {
      _day = day;
      _start = padStart(day, _now);
    });
  }

  // -- Leaving -----------------------------------------------------------------

  Future<void> _back() async {
    _finishEditing();
    if (!_changed) return _leave();
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: _isNew ? 'Leave this plan?' : 'Leave without saving?',
      actions: [
        if (_isNew)
          const AscentAction('draft', 'Keep as draft', AppIcons.bookmarkBorder),
        AscentAction(
          'discard',
          _isNew ? 'Discard it' : 'Discard changes',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    final drafts = ref.read(planDraftProvider.notifier);
    if (pick == 'draft') {
      _addTyped();
      await drafts.save(_snapshot);
    } else if (_isNew) {
      await drafts.clear();
    }
    _leave();
  }

  void _leave() {
    if (!mounted) return;
    context.canPop() ? context.pop() : context.go(yourPlansRoute);
  }

  Future<void> _done() async {
    _finishEditing();
    _addTyped();
    if (_lines.isEmpty || _saving) return;
    setState(() => _saving = true);
    AscentHaptics.lightImpact();
    final db = ref.read(databaseProvider);
    final store = ref.read(buddyPlansProvider);
    final times = padTimes(_lines, _day, start: _start);
    if (_isNew) {
      final receipt = await BuddyPlanWriter(
        db,
      ).add(padToPlan(_name.text, _day, _lines, start: _start));
      await ref.read(planDraftProvider.notifier).clear();
      if (!mounted) return;
      final id = receipt['plan'] as String?;
      AscentSnackBar.undo(
        context,
        message: 'Plan added to your day',
        onUndo: () => BuddyPlanWriter(db).remove(receipt),
      );
      id == null ? _leave() : context.pushReplacement(planRoute(id));
      return;
    }
    // Changing a plan: only what changed is written, then one Undo.
    final id = widget.planId!;
    final page = await store.page(id);
    final undos = <PlanUndo>[];
    final kept = <int>{};
    if (page != null) {
      if (_name.text.trim().isNotEmpty && _name.text.trim() != page.title) {
        if (await store.rename(id, _name.text.trim()) case final u?) {
          undos.add(u);
        }
      }
      final before = {for (final s in page.live.steps) s.taskId: s};
      for (final (i, l) in _lines.indexed) {
        final at = times[i];
        if (l.taskId case final taskId? when before.containsKey(taskId)) {
          kept.add(taskId);
          final s = before[taskId]!;
          if (s.title == l.title && s.at == at && s.minutes == l.minutes) {
            continue;
          }
          final u = await store.editStep(
            id,
            taskId,
            title: l.title,
            at: at,
            minutes: l.minutes,
            remind: !page.live.quiet.contains(taskId),
          );
          if (u != null) undos.add(u);
        } else {
          final u = await store.addStep(
            id,
            title: l.title,
            at: at,
            minutes: l.minutes,
            remind: true,
          );
          if (u != null) undos.add(u);
        }
      }
      for (final s in page.live.steps) {
        if (s.taskId == null || kept.contains(s.taskId) || s.done) continue;
        final u = await store.removeStep(id, s.taskId!);
        if (u != null) undos.add(u);
      }
      if (undos.isNotEmpty) await store.adoptToday(id);
    }
    if (!mounted) return;
    if (undos.isNotEmpty) {
      AscentSnackBar.undo(
        context,
        message: 'Plan changed',
        onUndo: () async {
          for (final u in undos.reversed) {
            await u();
          }
        },
      );
    }
    _leave();
  }

  // -- Screen --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final times = padTimes(_lines, _day, start: _start);
    final today = DateTime(_now.year, _now.month, _now.day);
    final dayLabel = _day == today
        ? 'Today'
        : _day == today.add(const Duration(days: 1))
        ? 'Tomorrow'
        : DateFormat('EEE d MMM').format(_day);
    final analysis = ref.watch(dayScheduleProvider(_day)).value;
    final padMinutes = _lines.fold<int>(
      0,
      (sum, l) => sum + ((l.minutes ?? 0) > 0 ? l.minutes! : 30),
    );
    final existingTaskIds = {
      for (final l in _lines)
        if (l.taskId != null) l.taskId!,
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_back());
      },
      child: AscentBackdrop(
        tone: BackdropTone.things,
        child: AscentScaffold(
          title: _isNew ? 'New plan' : 'Change plan',
          backgroundColor: Colors.transparent,
          onBack: _back,
          showFeatureHelp: false,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: AscentButton.primary(
                key: const ValueKey('pad_done'),
                compact: true,
                label: _isNew ? 'Add' : 'Done',
                loading: _saving,
                onPressed: _lines.isEmpty && _next.text.trim().isEmpty
                    ? null
                    : _done,
              ),
            ),
          ],
          body: _loading
              ? const SizedBox.shrink()
              : ListView(
                  key: const ValueKey('plan_pad'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    TextField(
                      key: const ValueKey('pad_name'),
                      controller: _name,
                      textCapitalization: TextCapitalization.sentences,
                      style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                      decoration: InputDecoration(
                        hintText: 'Name it (optional)',
                        hintStyle: AscentTextStyles.nowTitle.copyWith(
                          color: t.labelTertiary,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AscentButton.ghost(
                        key: const ValueKey('pad_day'),
                        compact: true,
                        icon: AppIcons.calendarToday,
                        label: dayLabel,
                        onPressed: _pickDay,
                      ),
                    ),
                    if (analysis != null) ...[
                      const SizedBox(height: 8),
                      _DayLoadBar(
                        analysis: analysis,
                        padMinutes: padMinutes,
                        isNew: _isNew,
                      ),
                    ],
                    const SizedBox(height: 10),
                    AscentCard.solid(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          ReorderableListView.builder(
                            key: const ValueKey('pad_lines'),
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            buildDefaultDragHandles: false,
                            itemCount: _lines.length,
                            onReorderItem: (from, to) =>
                                _set(() => _lines = padMove(_lines, from, to)),
                            itemBuilder: (_, i) => _line(
                              i,
                              times[i],
                              analysis: analysis,
                              existingTaskIds: existingTaskIds,
                            ),
                          ),
                          _newLine(t),
                        ],
                      ),
                    ),
                    if (_lines.isEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Type or tap the mic — one line per item, like '
                        '“Gym 45m” or “Call mom at 7 pm”. Tap any line to adjust.',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _line(
    int i,
    DateTime at, {
    DayScheduleAnalysis? analysis,
    Set<int> existingTaskIds = const {},
  }) {
    final t = context.tokens;
    final l = _lines[i];
    final own = l.time != null;
    final mins = (l.minutes ?? 0) > 0 ? l.minutes! : 30;
    final time = DateFormat('h:mm a').format(at).toLowerCase();
    final conflicts = analysis == null
        ? const <BusyBlock>[]
        : analysis
              .conflictsWith(at, at.add(Duration(minutes: mins)))
              .where(
                (b) => b.taskId == null || !existingTaskIds.contains(b.taskId),
              )
              .toList();
    final hit = conflicts.isEmpty ? null : conflicts.first;
    final nextSlot = (hit != null && analysis != null)
        ? analysis.nextFreeSlot(mins, after: hit.end)
        : null;
    final len = l.minutes == null
        ? '–'
        : l.minutes! < 60
        ? '${l.minutes} min'
        : l.minutes! % 60 == 0
        ? '${l.minutes! ~/ 60} h'
        : '${l.minutes! ~/ 60} h ${l.minutes! % 60}';
    return Dismissible(
      key: ValueKey('pad_line_${identityHashCode(l)}_$i'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: t.danger.withValues(alpha: .12),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(AppIcons.deleteOutline, color: t.danger),
      ),
      onDismissed: (_) => _remove(i),
      child: ReorderableDelayedDragStartListener(
        index: i,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            color: hit != null ? t.warning.withValues(alpha: 0.06) : null,
            border: Border(bottom: BorderSide(color: t.separator)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Time $time. Change it',
                    excludeSemantics: true,
                    child: InkWell(
                      key: ValueKey('pad_time_$i'),
                      onTap: () => _pickTime(i, at),
                      child: Container(
                        width: 92,
                        constraints: const BoxConstraints(minHeight: 52),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hit != null
                                    ? t.warning
                                    : own
                                    ? t.action
                                    : t.separator,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                time,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    AscentTextStyles.tabular(
                                      AscentTextStyles.meta,
                                    ).copyWith(
                                      color: hit != null
                                          ? t.warning
                                          : own
                                          ? t.label
                                          : t.labelTertiary,
                                      fontWeight: own || hit != null
                                          ? FontWeight.w600
                                          : null,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _editing == i
                        ? TextField(
                            key: ValueKey('pad_edit_$i'),
                            controller: _edit,
                            autofocus: true,
                            textCapitalization: TextCapitalization.sentences,
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                            ),
                            onSubmitted: (_) => _finishEditing(),
                            onTapOutside: (_) => _finishEditing(),
                          )
                        : InkWell(
                            key: ValueKey('pad_title_$i'),
                            onTap: () => _startEditing(i),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 52),
                              alignment: Alignment.centerLeft,
                              child: Text(
                                l.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.row.copyWith(
                                  color: t.label,
                                ),
                              ),
                            ),
                          ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Length $len. Change it',
                    excludeSemantics: true,
                    child: InkWell(
                      key: ValueKey('pad_len_$i'),
                      onTap: () => _pickLength(i),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: 52,
                          minWidth: 64,
                        ),
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 14, left: 8),
                        child: Text(
                          len,
                          style: AscentTextStyles.tabular(
                            AscentTextStyles.meta,
                          ).copyWith(color: t.labelSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (hit != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    children: [
                      Icon(AppIcons.warningAmber, size: 13, color: t.warning),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Overlaps ${hit.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.caption.copyWith(
                            color: t.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (nextSlot != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _set(() {
                            _lines = [..._lines];
                            _lines[i] = _lines[i].copyWith(
                              time:
                                  '${nextSlot.hour.toString().padLeft(2, '0')}:${nextSlot.minute.toString().padLeft(2, '0')}',
                            );
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            child: Text(
                              'Move to ${DateFormat('h:mm a').format(nextSlot).toLowerCase()}',
                              style: AscentTextStyles.caption.copyWith(
                                color: t.action,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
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

  Widget _newLine(AscentTokens t) => Row(
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 14, right: 10),
        child: Icon(AppIcons.add, size: 18, color: t.action),
      ),
      Expanded(
        child: TextField(
          key: const ValueKey('pad_next'),
          controller: _next,
          focusNode: _nextFocus,
          autofocus: _isNew && _lines.isEmpty,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          style: AscentTextStyles.row.copyWith(color: t.label),
          decoration: InputDecoration(
            hintText: _lines.isEmpty ? 'e.g. Gym 45m' : 'Add a line',
            hintStyle: AscentTextStyles.row.copyWith(color: t.labelTertiary),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _addTyped(),
        ),
      ),
      VoiceMicButton(
        key: const ValueKey('pad_next_mic'),
        controller: _next,
        tooltip: 'Dictate plan item',
        onChanged: (_) => setState(() {}),
      ),
    ],
  );
}

/// Calm day-load & free-time bar at the top of PlanPadScreen.
class _DayLoadBar extends StatelessWidget {
  const _DayLoadBar({
    required this.analysis,
    required this.padMinutes,
    required this.isNew,
  });

  final DayScheduleAnalysis analysis;
  final int padMinutes;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final total = analysis.plannedMinutes + (isNew ? padMinutes : 0);
    final avail = analysis.availableMinutes;
    final free = (avail - total).clamp(0, avail);
    final over = total > avail;
    final frac = avail <= 0 ? 0.0 : (total / avail).clamp(0.0, 1.0);
    final accent = over ? t.warning : t.action;

    return Container(
      key: const ValueKey('pad_load_bar'),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: t.recessed,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: over ? t.warning.withValues(alpha: 0.45) : t.separator,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  over
                      ? '${formatMinutesShort(total - avail)} over today’s window'
                      : '${formatMinutesShort(total)} planned · ${formatMinutesShort(free)} free',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: over ? t.warning : t.labelSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 4,
              backgroundColor: t.separator.withValues(alpha: 0.6),
              valueColor: AlwaysStoppedAnimation(accent),
            ),
          ),
        ],
      ),
    );
  }
}
