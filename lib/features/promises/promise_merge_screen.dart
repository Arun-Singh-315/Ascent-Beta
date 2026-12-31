import 'package:drift/drift.dart' show Value;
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
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// Merges 2–3 related promises into one unified promise, sorting start date
/// (earliest), validity/end date (latest or ongoing), check-in history (`kept`
/// wins), and letting the user give it a new name & code word.
class PromiseMergeScreen extends ConsumerStatefulWidget {
  const PromiseMergeScreen({super.key, required this.selected});
  final List<PromiseView> selected;

  @override
  ConsumerState<PromiseMergeScreen> createState() => _PromiseMergeScreenState();
}

class _PromiseMergeScreenState extends ConsumerState<PromiseMergeScreen> {
  late final TextEditingController _name;
  late final TextEditingController _codeWord;
  late DateTime _startDay;
  DateTime? _endDay;
  bool _ongoing = false;
  bool _locked = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final sorted = [...widget.selected]
      ..sort((a, b) => a.promise.startDay.compareTo(b.promise.startDay));
    _startDay = dayOf(sorted.first.promise.startDay);

    if (sorted.any((p) => p.promise.lengthDays == null)) {
      _ongoing = true;
      _endDay = null;
    } else {
      DateTime latest = _startDay;
      for (final p in sorted) {
        final end = dayOf(p.promise.startDay).add(
          Duration(days: (p.promise.lengthDays! - 1).clamp(0, 365)),
        );
        if (end.isAfter(latest)) latest = end;
      }
      _endDay = latest;
    }

    _name = TextEditingController();
    _codeWord = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final metaStore = ref.read(promiseMetaStoreProvider);
    _locked = widget.selected.any((p) => metaStore.read(p.id).isLocked);
  }

  @override
  void dispose() {
    _name.dispose();
    _codeWord.dispose();
    super.dispose();
  }

  int? get _lengthDays {
    if (_ongoing || _endDay == null) return null;
    final diff = DateTime.utc(_endDay!.year, _endDay!.month, _endDay!.day)
        .difference(DateTime.utc(_startDay.year, _startDay.month, _startDay.day))
        .inDays;
    return (diff + 1).clamp(1, 365);
  }

  Future<void> _pickStart() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _startDay,
      firstDate: DateTime(_startDay.year - 2),
      lastDate: DateTime(_startDay.year + 2),
      helpText: 'Merged start date',
    );
    if (d != null && mounted) {
      setState(() {
        _startDay = dayOf(d);
        if (_endDay != null && _endDay!.isBefore(_startDay)) {
          _endDay = _startDay;
        }
      });
    }
  }

  Future<void> _pickEnd() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _endDay ?? _startDay.add(const Duration(days: 20)),
      firstDate: _startDay,
      lastDate: _startDay.add(const Duration(days: 364)),
      helpText: 'Merged end date',
    );
    if (d != null && mounted) {
      setState(() {
        _ongoing = false;
        _endDay = dayOf(d);
      });
    }
  }

  Future<void> _merge() async {
    final title = _name.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give the merged promise a new name.');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final svc = ref.read(promiseServiceProvider);
      final metaStore = ref.read(promiseMetaStoreProvider);
      final mergedNotes = <String, String>{};
      final origins = <String>[];
      final combinedPoints = <PromisePoint>[];
      int? reviewMinute;
      for (final p in widget.selected) {
        final m = metaStore.read(p.id);
        mergedNotes.addAll(m.nightNotes);
        origins.add(m.safeLabel(p.title));
        reviewMinute ??= p.promise.nudgeMinute;

        if (m.points.isNotEmpty) {
          combinedPoints.addAll(m.points);
        } else {
          // Turn each single-line source promise into a selectable point
          // carrying its why note and dated night reflections!
          final migratedLogs = <String, PromisePointLog>{
            for (final e in m.nightNotes.entries)
              e.key: PromisePointLog(note: e.value),
          };
          for (final ci in p.checkIns) {
            final k = promiseDayKey(dayOf(ci.day));
            final prev = migratedLogs[k] ?? const PromisePointLog();
            migratedLogs[k] = prev.copyWith(status: ci.result);
          }
          combinedPoints.add(
            PromisePoint(
              id: newPromisePointId(),
              text: p.title,
              note: (p.promise.why ?? '').trim(),
              dayLogs: migratedLogs,
            ),
          );
        }
      }

      final newId = await svc.mergePromises(
        sourceIds: [for (final p in widget.selected) p.id],
        title: title,
        startDay: _startDay,
        lengthDays: _lengthDays,
        nudgeMinute: null,
      );
      final alias = _codeWord.text.trim();
      await metaStore.save(
        newId,
        PromiseMeta(
          codeWord: alias.isEmpty ? null : alias,
          isLocked: _locked,
          encouragementEnabled: true,
          points: combinedPoints,
          mergedFrom: origins,
          nightNotes: mergedNotes,
        ),
      );
      if (reviewMinute != null) {
        await svc.edit(newId, nudgeMinute: Value(reviewMinute));
      }
      for (final old in widget.selected) {
        await metaStore.delete(old.id);
      }
      ref.invalidate(promiseMetaProvider(newId));
      if (!mounted) return;
      AscentHaptics.mediumImpact();
      AscentSnackBar.show(
        context,
        message: 'Merged ${widget.selected.length} promises into one.',
      );
      Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final metaStore = ref.read(promiseMetaStoreProvider);

    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(AppIcons.arrowBack, color: t.label),
                  ),
                  Text(
                    'Merge promises',
                    style: AscentTextStyles.cardTitle.copyWith(
                      color: t.label,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpace.s20),
                children: [
                  Text(
                    'Combining ${widget.selected.length} promises into one.',
                    style: AscentTextStyles.screenTitle.copyWith(
                      color: t.label,
                      fontSize: 24,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Dates are sorted from earliest start to latest end, and your kept days stay saved.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: t.separator),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, p) in widget.selected.indexed) ...[
                          if (i > 0) Divider(height: 16, color: t.separator),
                          Text(
                            metaStore.read(p.id).safeLabel(p.title),
                            style: AscentTextStyles.meta.copyWith(
                              color: t.label,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'Started ${DateFormat('d MMM yyyy').format(p.promise.startDay)} · ${p.progress.kept} kept',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontSize: 11.6,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    key: const ValueKey('merge_name_input'),
                    controller: _name,
                    textCapitalization: TextCapitalization.sentences,
                    style: AscentTextStyles.body.copyWith(color: t.label),
                    decoration: InputDecoration(
                      labelText: 'New promise name',
                      hintText: 'Write the unified promise',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('merge_code_word_input'),
                    controller: _codeWord,
                    textCapitalization: TextCapitalization.words,
                    style: AscentTextStyles.body.copyWith(color: t.label),
                    decoration: InputDecoration(
                      labelText: 'New code word (optional)',
                      hintText: 'Shown on Home & reminders',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: t.separator),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Start date'),
                          trailing: TextButton(
                            onPressed: _pickStart,
                            child: Text(DateFormat('d MMM yyyy').format(_startDay)),
                          ),
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Ongoing (no end date)'),
                          value: _ongoing,
                          onChanged: (v) => setState(() => _ongoing = v),
                        ),
                        if (!_ongoing)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Valid until'),
                            trailing: TextButton(
                              onPressed: _pickEnd,
                              child: Text(
                                DateFormat('d MMM yyyy').format(
                                  _endDay ?? _startDay,
                                ),
                              ),
                            ),
                          ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Hide behind lock'),
                          value: _locked,
                          onChanged: (v) => setState(() => _locked = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                10,
                AppSpace.s20,
                16,
              ),
              decoration: BoxDecoration(
                color: t.canvas,
                border: Border(top: BorderSide(color: t.separator)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  AscentButton.primary(
                    key: const ValueKey('merge_confirm_button'),
                    label: _saving ? 'Merging…' : 'Merge into one promise',
                    expanded: true,
                    onPressed: _saving ? null : _merge,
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
