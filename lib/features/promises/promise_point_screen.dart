import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// Soft, personal micro-management & journaling page for ONE individual point
/// inside a cluster promise.
///
/// Users can write freely about that exact point (why it matters, triggers,
/// personal notes), record today's honest status + tonight's dated note,
/// customize its cadence / dates / state, promote it to its own promise,
/// or read its past dated reflections.
class PromisePointScreen extends ConsumerStatefulWidget {
  const PromisePointScreen({
    super.key,
    required this.promiseView,
    required this.pointId,
  });

  final PromiseView promiseView;
  final String pointId;

  @override
  ConsumerState<PromisePointScreen> createState() => _PromisePointScreenState();
}

class _PromisePointScreenState extends ConsumerState<PromisePointScreen> {
  late final TextEditingController _textCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _todayNoteCtrl;
  bool _seeded = false;
  bool _showCustomize = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController();
    _noteCtrl = TextEditingController();
    _todayNoteCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _noteCtrl.dispose();
    _todayNoteCtrl.dispose();
    super.dispose();
  }

  void _seedIfNeeded(PromisePoint point) {
    if (_seeded) return;
    _seeded = true;
    final today = dayOf(DateTime.now());
    _textCtrl.text = point.text;
    _noteCtrl.text = point.note;
    _todayNoteCtrl.text = point.logOn(today)?.note ?? '';
  }

  Future<void> _persistText({bool silent = true}) async {
    final meta = ref.read(promiseMetaProvider(widget.promiseView.id));
    final idx = meta.points.indexWhere((p) => p.id == widget.pointId);
    if (idx == -1) return;
    final current = meta.points[idx];
    final nextText = _textCtrl.text.trim();
    final nextNote = _noteCtrl.text.trim();
    final nextTodayNote = _todayNoteCtrl.text.trim();
    final today = dayOf(DateTime.now());
    final prevTodayLog = current.logOn(today) ?? const PromisePointLog();

    var updated = current.copyWith(
      text: nextText.isEmpty ? current.text : nextText,
      note: nextNote,
    );
    if (nextTodayNote != prevTodayLog.note) {
      updated = updated.withDayLog(
        today,
        prevTodayLog.copyWith(note: nextTodayNote),
      );
    }
    await ref
        .read(promiseMetaProvider(widget.promiseView.id).notifier)
        .updatePoint(updated);
    if (mounted) {
      setState(() => _dirty = false);
      if (!silent) {
        AscentHaptics.lightImpact();
        AscentSnackBar.show(context, message: 'Saved');
      }
    }
  }

  Future<void> _setStatus(PromisePoint point, String? nextStatus) async {
    await _persistText(silent: true);
    AscentHaptics.selectionClick();
    final today = dayOf(DateTime.now());
    final currentStatus = point.statusOn(today);
    final clear = nextStatus == null || currentStatus == nextStatus;
    await ref
        .read(promiseMetaProvider(widget.promiseView.id).notifier)
        .setPointDayLog(
          point.id,
          today,
          status: clear ? null : nextStatus,
          clearStatus: clear,
        );
  }

  Future<void> _updateRule(PromisePoint next) async {
    await _persistText(silent: true);
    AscentHaptics.selectionClick();
    await ref
        .read(promiseMetaProvider(widget.promiseView.id).notifier)
        .updatePoint(next);
  }

  Future<void> _pickCustomDate({
    required PromisePoint point,
    required bool isStart,
  }) async {
    final fallback = isStart
        ? dayOf(widget.promiseView.promise.startDay)
        : dayOf(widget.promiseView.promise.startDay).add(
            Duration(days: (widget.promiseView.promise.lengthDays ?? 21) - 1),
          );
    final raw = isStart ? point.customStartDay : point.customEndDay;
    DateTime init = fallback;
    if (raw != null && raw.length == 10) {
      init = DateTime.tryParse(raw) ?? fallback;
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(init.year - 2),
      lastDate: DateTime(init.year + 2),
      helpText: isStart ? 'Point start date' : 'Point end date',
    );
    if (picked == null || !mounted) return;
    final key = promiseDayKey(dayOf(picked));
    await _updateRule(
      isStart
          ? point.copyWith(customStartDay: key)
          : point.copyWith(customEndDay: key),
    );
  }

  Future<void> _promoteToStandalone(PromisePoint point) async {
    await _persistText(silent: true);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make this its own promise?'),
        content: const Text(
          'This point moves out into a standalone promise with its own note and journal history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Move out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final svc = ref.read(promiseServiceProvider);
    final metaStore = ref.read(promiseMetaStoreProvider);
    final parentMeta = metaStore.read(widget.promiseView.id);
    final start = point.customStartDay != null
        ? (DateTime.tryParse(point.customStartDay!) ??
              dayOf(widget.promiseView.promise.startDay))
        : dayOf(widget.promiseView.promise.startDay);
    int? lengthDays = widget.promiseView.promise.lengthDays;
    if (point.customEndDay != null) {
      final end = DateTime.tryParse(point.customEndDay!);
      if (end != null) {
        final diff = DateTime.utc(end.year, end.month, end.day)
            .difference(DateTime.utc(start.year, start.month, start.day))
            .inDays;
        lengthDays = (diff + 1).clamp(1, 365);
      }
    }

    final newId = await svc.create(
      title: point.text,
      startDay: start,
      lengthDays: lengthDays,
      why: point.note.trim().isEmpty ? null : point.note.trim(),
    );
    final transferredNotes = <String, String>{
      for (final e in point.dayLogs.entries)
        if (e.value.note.trim().isNotEmpty) e.key: e.value.note.trim(),
    };
    await metaStore.save(
      newId,
      PromiseMeta(
        isLocked: parentMeta.isLocked,
        encouragementEnabled: parentMeta.encouragementEnabled,
        encouragementTone: parentMeta.encouragementTone,
        nightNotes: transferredNotes,
      ),
    );
    for (final e in point.dayLogs.entries) {
      final st = e.value.status;
      if (st == 'kept' || st == 'missed') {
        final d = DateTime.tryParse(e.key);
        if (d != null) await svc.checkIn(newId, st!, day: d);
      }
    }
    await ref
        .read(promiseMetaProvider(widget.promiseView.id).notifier)
        .removePoint(point.id);
    ref.invalidate(promiseMetaProvider(newId));

    if (!mounted) return;
    AscentHaptics.mediumImpact();
    AscentSnackBar.show(context, message: 'Moved to its own promise');
    Navigator.of(context).pop();
  }

  Future<void> _deletePoint(PromisePoint point) async {
    final notifier = ref.read(
      promiseMetaProvider(widget.promiseView.id).notifier,
    );
    final current = ref.read(promiseMetaProvider(widget.promiseView.id));
    final idx = current.points.indexWhere((p) => p.id == point.id);
    await notifier.removePoint(point.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    AscentSnackBar.undo(
      context,
      message: 'Point removed',
      onUndo: () => notifier.restorePoint(point, idx < 0 ? 0 : idx),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final meta = ref.watch(promiseMetaProvider(widget.promiseView.id));
    final point = meta.points.cast<PromisePoint?>().firstWhere(
      (p) => p?.id == widget.pointId,
      orElse: () => null,
    );

    if (point == null) {
      return Scaffold(
        backgroundColor: t.canvas,
        body: const SafeArea(child: Center(child: Text('Point not found'))),
      );
    }

    _seedIfNeeded(point);
    final today = dayOf(DateTime.now());
    final todayStatus = point.statusOn(today);
    final parentLabel = meta.hasCodeWord
        ? '◈ ${meta.codeWord!.trim()}'
        : (meta.hasExplicitHeading ? widget.promiseView.title : 'Promise');

    final historyEntries = point.dayLogs.entries
        .where((e) => !e.value.isEmpty)
        .toList()
      ..sort((a, b) => b.key.compareTo(a.key));

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _dirty) {
          _persistText(silent: true);
        }
      },
      child: Scaffold(
        backgroundColor: t.canvas,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                t.commit.withValues(alpha: dark ? 0.12 : 0.05),
                t.canvas,
                t.canvas,
              ],
              stops: const [0, 0.28, 1],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 14, 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () async {
                          await _persistText(silent: true);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        icon: Icon(AppIcons.arrowBack, color: t.label),
                      ),
                      Expanded(
                        child: Text(
                          parentLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontSize: 12.8,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (_dirty)
                        TextButton(
                          onPressed: () => _persistText(silent: false),
                          child: Text(
                            'Save',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.commit,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.s24,
                      AppSpace.s12,
                      AppSpace.s24,
                      AppSpace.s32,
                    ),
                    children: [
                      TextField(
                        key: const ValueKey('promise_point_title'),
                        controller: _textCtrl,
                        minLines: 1,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() => _dirty = true),
                        style: AscentTextStyles.thoughtBook(25, height: 1.28)
                            .copyWith(
                              color: t.label,
                              fontWeight: FontWeight.w600,
                            ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Your commitment',
                          hintStyle: AscentTextStyles.thoughtBook(25).copyWith(
                            color: t.labelTertiary,
                          ),
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          '${point.keptCount} kept',
                          if (point.isCore) 'Core',
                          if (point.ruleSummary() != null) point.ruleSummary()!,
                        ].join(' · '),
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                          fontSize: 12.2,
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Quiet today toggle row
                      Row(
                        children: [
                          _SoftStatusOption(
                            label: 'Kept',
                            selected: todayStatus == 'kept',
                            activeColor: t.success,
                            onTap: () => _setStatus(point, 'kept'),
                          ),
                          const SizedBox(width: 10),
                          _SoftStatusOption(
                            label: 'Struggled',
                            selected: todayStatus == 'missed',
                            activeColor: t.warning,
                            onTap: () => _setStatus(point, 'missed'),
                          ),
                          const SizedBox(width: 10),
                          _SoftStatusOption(
                            label: 'Skip',
                            selected: todayStatus == 'skipped',
                            activeColor: t.labelSecondary,
                            onTap: () => _setStatus(point, 'skipped'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),

                      // Personal writing area dedicated to this single point
                      Text(
                        'About this point',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: t.separator.withValues(alpha: dark ? 0.9 : 0.85),
                          ),
                        ),
                        child: TextField(
                          key: const ValueKey('promise_point_note'),
                          controller: _noteCtrl,
                          minLines: 4,
                          maxLines: 10,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => setState(() => _dirty = true),
                          style: AscentTextStyles.thoughtBook(15.5, height: 1.58)
                              .copyWith(color: t.label),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            hintText:
                                'Why does this matter to you? What usually trips you up, and what helps?',
                            hintStyle: AscentTextStyles.thoughtBook(
                              15,
                              height: 1.55,
                            ).copyWith(
                              color: t.labelTertiary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Today's dated reflection specifically for this point
                      Text(
                        'Note for ${DateFormat('d MMM').format(today)}',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: t.separator.withValues(alpha: dark ? 0.9 : 0.85),
                          ),
                        ),
                        child: TextField(
                          key: const ValueKey('promise_point_today_note'),
                          controller: _todayNoteCtrl,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => setState(() => _dirty = true),
                          style: AscentTextStyles.thoughtBook(14.8, height: 1.5)
                              .copyWith(color: t.label),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            hintText: 'How did this one feel today?',
                            hintStyle: AscentTextStyles.meta.copyWith(
                              color: t.labelTertiary,
                              fontSize: 13.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Quiet collapsible customization panel
                      InkWell(
                        key: const ValueKey('promise_point_customize_toggle'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          AscentHaptics.selectionClick();
                          setState(() => _showCustomize = !_showCustomize);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Text(
                                'Customize this point',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                  fontSize: 13.2,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                _showCustomize
                                    ? AppIcons.expandLess
                                    : AppIcons.expandMore,
                                size: 20,
                                color: t.labelTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, color: t.separator),
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 220),
                        crossFadeState: _showCustomize
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        firstChild: const SizedBox.shrink(),
                        secondChild: Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Core priority toggle
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                value: point.isCore,
                                onChanged: (v) =>
                                    _updateRule(point.copyWith(isCore: v)),
                                title: Text(
                                  'Core point',
                                  style: AscentTextStyles.body.copyWith(
                                    color: t.label,
                                    fontSize: 14.5,
                                  ),
                                ),
                                subtitle: Text(
                                  'Gently marks this as a non-negotiable inside the promise.',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelTertiary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              _SectionLabel(text: 'State'),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  for (final st in PromisePointState.values) ...[
                                    if (st != PromisePointState.active)
                                      const SizedBox(width: 8),
                                    Expanded(
                                      child: _SoftRuleButton(
                                        label: st.label,
                                        selected: point.state == st,
                                        onTap: () => _updateRule(
                                          point.copyWith(state: st),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 16),
                              _SectionLabel(text: 'Rhythm'),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  for (final c in PromisePointCadence.values) ...[
                                    if (c != PromisePointCadence.daily)
                                      const SizedBox(width: 8),
                                    Expanded(
                                      child: _SoftRuleButton(
                                        label: c.label,
                                        selected: point.cadence == c,
                                        onTap: () => _updateRule(
                                          point.copyWith(cadence: c),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (point.cadence == PromisePointCadence.weekly) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Text(
                                      'Times per week',
                                      style: AscentTextStyles.meta.copyWith(
                                        color: t.labelSecondary,
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      onPressed: point.weeklyTarget <= 1
                                          ? null
                                          : () => _updateRule(
                                              point.copyWith(
                                                weeklyTarget:
                                                    point.weeklyTarget - 1,
                                              ),
                                            ),
                                      icon: const Icon(AppIcons.remove),
                                      iconSize: 18,
                                    ),
                                    Text(
                                      '${point.weeklyTarget}',
                                      style: AscentTextStyles.body.copyWith(
                                        color: t.label,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: point.weeklyTarget >= 7
                                          ? null
                                          : () => _updateRule(
                                              point.copyWith(
                                                weeklyTarget:
                                                    point.weeklyTarget + 1,
                                              ),
                                            ),
                                      icon: const Icon(AppIcons.add),
                                      iconSize: 18,
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 16),
                              _SectionLabel(text: 'Dates'),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => _pickCustomDate(
                                        point: point,
                                        isStart: true,
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: t.label,
                                        side: BorderSide(color: t.separator),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      child: Text(
                                        point.customStartDay == null
                                            ? 'Parent start'
                                            : _fmtKey(point.customStartDay!),
                                        style: AscentTextStyles.meta.copyWith(
                                          fontSize: 12.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => _pickCustomDate(
                                        point: point,
                                        isStart: false,
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: t.label,
                                        side: BorderSide(color: t.separator),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      child: Text(
                                        point.customEndDay == null
                                            ? 'Parent end'
                                            : _fmtKey(point.customEndDay!),
                                        style: AscentTextStyles.meta.copyWith(
                                          fontSize: 12.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (point.hasCustomDates)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                    onPressed: () => _updateRule(
                                      point.copyWith(
                                        clearCustomStart: true,
                                        clearCustomEnd: true,
                                      ),
                                    ),
                                    child: const Text('Follow parent dates'),
                                  ),
                                ),
                              const SizedBox(height: 12),
                              Divider(height: 1, color: t.separator),
                              const SizedBox(height: 8),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                leading: Icon(
                                  AppIcons.openInNew,
                                  size: 18,
                                  color: t.labelSecondary,
                                ),
                                title: Text(
                                  'Move to its own promise',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.label,
                                    fontSize: 13.5,
                                  ),
                                ),
                                onTap: () => _promoteToStandalone(point),
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                leading: Icon(
                                  AppIcons.deleteOutline,
                                  size: 18,
                                  color: t.danger,
                                ),
                                title: Text(
                                  'Remove this point',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.danger,
                                    fontSize: 13.5,
                                  ),
                                ),
                                onTap: () => _deletePoint(point),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (historyEntries.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        _SectionLabel(text: 'Past reflections'),
                        const SizedBox(height: 10),
                        for (final e in historyEntries.take(14)) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 60,
                                  child: Text(
                                    _fmtKey(e.key),
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.labelTertiary,
                                      fontSize: 11.8,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (e.value.status != null)
                                        Text(
                                          switch (e.value.status) {
                                            'kept' => 'Kept',
                                            'missed' => 'Struggled',
                                            _ => 'Skipped',
                                          },
                                          style: AscentTextStyles.meta.copyWith(
                                            color: e.value.status == 'kept'
                                                ? t.success
                                                : e.value.status == 'missed'
                                                ? t.warning
                                                : t.labelSecondary,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12.2,
                                          ),
                                        ),
                                      if (e.value.note.trim().isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 2),
                                          child: Text(
                                            e.value.note.trim(),
                                            style: AscentTextStyles.thoughtBook(
                                              14,
                                              height: 1.48,
                                            ).copyWith(color: t.label),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _fmtKey(String key) {
    final d = DateTime.tryParse(key);
    if (d == null) return key;
    return DateFormat('d MMM').format(d);
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Text(
      text.toUpperCase(),
      style: AscentTextStyles.eyebrow.copyWith(
        color: t.labelTertiary,
        fontSize: 10.8,
        letterSpacing: 1.0,
      ),
    );
  }
}

class _SoftStatusOption extends StatelessWidget {
  const _SoftStatusOption({
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? activeColor.withValues(alpha: 0.12)
                : t.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? activeColor.withValues(alpha: 0.55)
                  : t.separator,
            ),
          ),
          child: Text(
            label,
            style: AscentTextStyles.meta.copyWith(
              color: selected ? activeColor : t.labelSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              fontSize: 13.2,
            ),
          ),
        ),
      ),
    );
  }
}

class _SoftRuleButton extends StatelessWidget {
  const _SoftRuleButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? t.commit.withValues(alpha: 0.12) : t.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? t.commit.withValues(alpha: 0.55) : t.separator,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            color: selected ? t.commit : t.labelSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
