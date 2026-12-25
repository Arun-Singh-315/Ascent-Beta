import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_parser.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/borderless_input.dart';
import 'promise_format_widgets.dart';

/// Opens the raw, distraction-free Promise writing screen (also used for editing).
Future<String?> showPromiseComposer(
  BuildContext context, {
  String? initial,
  PromiseView? editing,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute<String>(
    builder: (_) => PromiseComposerScreen(initial: initial, editing: editing),
  ),
);

/// Calm, raw, personal writing screen for making (or editing) a promise.
/// Starts with ONE spacious bordered input box — zero useless chips, zero noise.
/// All customization lives cleanly under the expandable `More options` panel:
/// - Calendar date range (`From → To`) or `Ongoing`
/// - Privacy `Code word` (shown on Home first card, reminders & popup)
/// - Lock toggle (hides real promise behind biometrics / Vault PIN)
/// - Night review reminder time
/// - Optional private `Why this matters`
/// - Occasional app-open encouragement popup toggle
class PromiseComposerScreen extends ConsumerStatefulWidget {
  const PromiseComposerScreen({super.key, this.initial, this.editing});

  final String? initial;
  final PromiseView? editing;

  @override
  ConsumerState<PromiseComposerScreen> createState() =>
      _PromiseComposerScreenState();
}

class _PromiseComposerScreenState extends ConsumerState<PromiseComposerScreen> {
  late final TextEditingController _promise;
  late final TextEditingController _codeWord;
  late final TextEditingController _why;

  late DateTime _visibleMonth;
  late DateTime _startDay;
  DateTime? _endDay;
  bool _ongoing = false;
  bool _isLocked = false;
  bool _encourage = true;
  PromiseViewStyle _viewStyle = PromiseViewStyle.cleanList;
  PromiseEncouragementTone _tone = PromiseEncouragementTone.quiet;
  int? _reviewMinute = 21 * 60 + 30; // Default: 9:30 PM quiet night review
  bool _showOptions = true; // All details upfront — never hidden!
  bool _saving = false;
  bool _seededMeta = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    final today = dayOf(DateTime.now());
    _promise = TextEditingController(
      text: editing?.title ?? (widget.initial ?? '').trim(),
    );
    _codeWord = TextEditingController();
    _why = TextEditingController(text: editing?.promise.why ?? '');
    _startDay = editing != null ? dayOf(editing.promise.startDay) : today;
    _visibleMonth = DateTime(_startDay.year, _startDay.month);
    if (editing != null) {
      if (editing.promise.lengthDays == null) {
        _ongoing = true;
        _endDay = null;
      } else {
        _endDay = _startDay.add(
          Duration(days: editing.promise.lengthDays! - 1),
        );
      }
      _reviewMinute = editing.promise.nudgeMinute;
      _showOptions = true;
    } else {
      _endDay = _startDay.add(const Duration(days: 20)); // quiet 21-day default
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seededMeta && widget.editing != null) {
      _seededMeta = true;
      final meta = ref.read(promiseMetaProvider(widget.editing!.id));
      _codeWord.text = meta.codeWord ?? '';
      _isLocked = meta.isLocked;
      _encourage = meta.encouragementEnabled;
      _viewStyle = meta.viewStyle;
      _tone = meta.encouragementTone;
      final rawSeed = meta.toEditableRawText(widget.editing!.title);
      if (rawSeed.isNotEmpty) {
        _promise.text = rawSeed;
      }
    }
  }

  @override
  void dispose() {
    _promise.dispose();
    _codeWord.dispose();
    _why.dispose();
    super.dispose();
  }

  int? _computedLengthDays() {
    if (_ongoing) return null;
    if (_endDay == null) return 21;
    final diff = DateTime.utc(_endDay!.year, _endDay!.month, _endDay!.day)
        .difference(DateTime.utc(_startDay.year, _startDay.month, _startDay.day))
        .inDays;
    return (diff + 1).clamp(1, 365);
  }

  String _rangeLabel() {
    if (_ongoing) return 'From ${DateFormat('d MMM yyyy').format(_startDay)} · Ongoing';
    final e = _endDay ?? _startDay;
    final days = _computedLengthDays() ?? 1;
    return '${DateFormat('d MMM').format(_startDay)} – ${DateFormat('d MMM yyyy').format(e)} · $days ${days == 1 ? 'day' : 'days'}';
  }

  String _timeLabel(int? minute) {
    if (minute == null) return 'Off';
    final t = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    return t.format(context);
  }

  void _pickCalendarDay(DateTime d) {
    AscentHaptics.selectionClick();
    final day = dayOf(d);
    setState(() {
      _ongoing = false;
      if (_endDay != null) {
        _startDay = day;
        _endDay = null;
      } else if (day.isBefore(_startDay)) {
        _endDay = _startDay;
        _startDay = day;
      } else {
        _endDay = day;
      }
    });
  }

  Future<void> _pickReviewTime() async {
    final init = _reviewMinute ?? (21 * 60 + 30);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: init ~/ 60, minute: init % 60),
      helpText: 'Night review reminder',
    );
    if (picked != null && mounted) {
      setState(() => _reviewMinute = picked.hour * 60 + picked.minute);
    }
  }

  Future<void> _save() async {
    final raw = _promise.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Write your promise first.');
      return;
    }
    final draft = parsePromiseDraft(raw);
    if (draft.heading.isEmpty) {
      setState(() => _error = 'Write your promise first.');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final svc = ref.read(promiseServiceProvider);
      final metaStore = ref.read(promiseMetaStoreProvider);
      final len = _computedLengthDays();
      final alias = _codeWord.text.trim();
      final whyText = _why.text.trim();

      String id;
      if (widget.editing != null) {
        id = widget.editing!.id;
        final prevMeta = metaStore.read(id);
        final nextMeta = buildMetaFromDraft(
          rawInput: raw,
          draft: draft,
          previous: prevMeta,
        ).copyWith(
          codeWord: alias.isEmpty ? null : alias,
          clearCodeWord: alias.isEmpty,
          isLocked: _isLocked,
          encouragementEnabled: _encourage,
          encouragementTone: _tone,
          viewStyle: _viewStyle,
        );
        await metaStore.save(id, nextMeta);
        await svc.edit(
          id,
          title: draft.heading,
          startDay: Value(_startDay),
          lengthDays: Value(len),
          nudgeMinute: Value(_reviewMinute),
          why: Value(whyText.isEmpty ? null : whyText),
        );
        ref.invalidate(promiseMetaProvider(id));
      } else {
        id = await svc.create(
          title: draft.heading,
          startDay: _startDay,
          lengthDays: len,
          nudgeMinute: null, // schedule after saving code word meta below!
          why: whyText.isEmpty ? null : whyText,
        );
        final nextMeta = buildMetaFromDraft(
          rawInput: raw,
          draft: draft,
        ).copyWith(
          codeWord: alias.isEmpty ? null : alias,
          clearCodeWord: alias.isEmpty,
          isLocked: _isLocked,
          encouragementEnabled: _encourage,
          encouragementTone: _tone,
          viewStyle: _viewStyle,
        );
        await metaStore.save(id, nextMeta);
        if (_reviewMinute != null) {
          await svc.edit(id, nudgeMinute: Value(_reviewMinute));
        }
        ref.invalidate(promiseMetaProvider(id));
      }

      if (!mounted) return;
      AscentHaptics.mediumImpact();
      AscentSnackBar.show(
        context,
        message: widget.editing != null
            ? 'Promise updated'
            : alias.isNotEmpty
            ? 'Promise sealed as “$alias”'
            : 'Promise sealed',
      );
      Navigator.of(context).pop(id);
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final isEdit = widget.editing != null;

    return Scaffold(
      backgroundColor: t.canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              dark
                  ? t.actionFill.withValues(alpha: 0.22)
                  : CalmBluePalette.recessed,
              t.canvas,
              t.canvas,
            ],
            stops: const [0, 0.22, 1],
          ),
        ),
        child: SafeArea(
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
                    Expanded(
                      child: Text(
                        isEdit ? 'Edit promise' : 'Make a promise',
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: t.label,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s20,
                    AppSpace.s16,
                    AppSpace.s20,
                    AppSpace.s24,
                  ),
                  children: [
                    Text(
                      isEdit ? 'Refine your vow.' : 'Between you\nand yourself.',
                      style: AscentTextStyles.thoughtBook(
                        30,
                        height: 1.16,
                      ).copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Write one honest line, or a few quiet points — however it comes out.',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 13.2,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Crisp Harbor writing box — zero inner TextField border
                    Container(
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: t.action.withValues(alpha: dark ? 0.35 : 0.22),
                          width: 1.2,
                        ),
                        boxShadow: dark
                            ? null
                            : const [
                                BoxShadow(
                                  color: CalmBluePalette.cardShadow,
                                  blurRadius: 16,
                                  offset: Offset(0, 5),
                                ),
                              ],
                      ),
                      padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            key: const ValueKey('promise_input'),
                            controller: _promise,
                            autofocus: !isEdit && (widget.initial ?? '').isEmpty,
                            minLines: 4,
                            maxLines: 10,
                            textCapitalization: TextCapitalization.sentences,
                            style: AscentTextStyles.thoughtBook(
                              17,
                              height: 1.52,
                            ).copyWith(color: t.label),
                            decoration: borderlessInputDecoration(
                              hintText: 'Write your promise here…',
                              hintStyle: AscentTextStyles.thoughtBook(
                                16.5,
                                height: 1.5,
                              ).copyWith(
                                color: t.labelTertiary,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            onChanged: (_) => setState(() => _error = null),
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: t.separator),
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final draft = parsePromiseDraft(_promise.text);
                              return PromiseFormatToolbar(
                                controller: _promise,
                                showSplit: draft.canSplitInline,
                                onSplit: () {
                                  final parts = splitInlinePromiseClauses(
                                    _promise.text,
                                  );
                                  if (parts.length < 2) return;
                                  AscentHaptics.selectionClick();
                                  setState(() {
                                    _promise.text = parts
                                        .map((p) => '• $p')
                                        .join('\n');
                                    _promise.selection =
                                        TextSelection.collapsed(
                                          offset: _promise.text.length,
                                        );
                                  });
                                },
                                onChanged: () => setState(() => _error = null),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    PromiseLivePreviewCard(rawText: _promise.text),
                    const SizedBox(height: 18),

                    // Clean expandable customize trigger
                    InkWell(
                      key: const ValueKey('promise_more_options'),
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        AscentHaptics.selectionClick();
                        setState(() => _showOptions = !_showOptions);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: t.separator),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Customize & privacy',
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.label,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      _rangeLabel(),
                                      if (_codeWord.text.trim().isNotEmpty)
                                        'Code: ${_codeWord.text.trim()}',
                                      if (_isLocked) 'Locked',
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.labelSecondary,
                                      fontSize: 11.8,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _showOptions
                                  ? AppIcons.expandLess
                                  : AppIcons.expandMore,
                              color: t.labelSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),

                    if (_showOptions) ...[
                      const SizedBox(height: 14),

                      // 1. Privacy Code Word & Security Lock
                      _OptionCard(
                        title: 'Privacy & code word',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: const ValueKey('promise_code_word_input'),
                              controller: _codeWord,
                              onChanged: (_) => setState(() {}),
                              textCapitalization: TextCapitalization.words,
                              style: AscentTextStyles.body.copyWith(
                                color: t.label,
                                fontSize: 14.5,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Code word (optional)',
                                hintText: 'Shown on Home & reminders instead',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Hide real promise behind lock',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                'Requires fingerprint / Vault PIN to reveal',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                  fontSize: 11.6,
                                ),
                              ),
                              value: _isLocked,
                              onChanged: (v) => setState(() => _isLocked = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 2. Date range calendar + 1-tap Harbor presets
                      _OptionCard(
                        title: 'How long',
                        trailing: _ongoing ? 'Ongoing' : '${_computedLengthDays() ?? 21} days',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                for (final preset in const [7, 21, 30]) ...[
                                  Expanded(
                                    child: PromiseSelectPill(
                                      label: '${preset}d',
                                      selected: !_ongoing &&
                                          _computedLengthDays() == preset,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 9,
                                      ),
                                      onTap: () {
                                        AscentHaptics.selectionClick();
                                        setState(() {
                                          _ongoing = false;
                                          _endDay = _startDay.add(
                                            Duration(days: preset - 1),
                                          );
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: PromiseSelectPill(
                                    label: 'Ongoing',
                                    selected: _ongoing,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    onTap: () {
                                      AscentHaptics.selectionClick();
                                      setState(() => _ongoing = true);
                                    },
                                  ),
                                ),
                              ],
                            ),
                            if (!_ongoing) ...[
                              const SizedBox(height: 12),
                              _PromiseRangeCalendar(
                                month: _visibleMonth,
                                start: _startDay,
                                end: _endDay,
                                accent: t.actionFill,
                                onPrev: () => setState(
                                  () => _visibleMonth = DateTime(
                                    _visibleMonth.year,
                                    _visibleMonth.month - 1,
                                  ),
                                ),
                                onNext: () => setState(
                                  () => _visibleMonth = DateTime(
                                    _visibleMonth.year,
                                    _visibleMonth.month + 1,
                                  ),
                                ),
                                onPick: _pickCalendarDay,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3. Night review & encouragement popup
                      _OptionCard(
                        title: 'Night review & encouragement',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Night review reminder',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                'Reflect once at night (uses code word if set)',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                  fontSize: 11.6,
                                ),
                              ),
                              trailing: TextButton(
                                onPressed: _pickReviewTime,
                                child: Text(_timeLabel(_reviewMinute)),
                              ),
                            ),
                            if (_reviewMinute != null)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () =>
                                      setState(() => _reviewMinute = null),
                                  child: Text(
                                    'Turn off reminder',
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.labelSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Occasional encouragement popup',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                'Quietly pauses screen on some opens to remind you',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                  fontSize: 11.6,
                                ),
                              ),
                              value: _encourage,
                              onChanged: (v) => setState(() => _encourage = v),
                            ),
                            if (_encourage) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  for (final tn
                                      in PromiseEncouragementTone.values) ...[
                                    if (tn != PromiseEncouragementTone.quiet)
                                      const SizedBox(width: 8),
                                    Expanded(
                                      child: PromiseSelectPill(
                                        label: tn.label,
                                        selected: _tone == tn,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 9,
                                        ),
                                        onTap: () {
                                          AscentHaptics.selectionClick();
                                          setState(() => _tone = tn);
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Display style for cluster points
                      _OptionCard(
                        title: 'Display style',
                        child: Row(
                          children: [
                            for (final vs in PromiseViewStyle.values) ...[
                              if (vs != PromiseViewStyle.cleanList)
                                const SizedBox(width: 8),
                              Expanded(
                                child: PromiseSelectPill(
                                  label: vs.label,
                                  selected: _viewStyle == vs,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  onTap: () {
                                    AscentHaptics.selectionClick();
                                    setState(() => _viewStyle = vs);
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 4. Optional private reason
                      _OptionCard(
                        title: 'Why this matters (optional)',
                        child: TextField(
                          controller: _why,
                          minLines: 2,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          style: AscentTextStyles.body.copyWith(
                            color: t.label,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Read this on hard days…',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) ...[
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    AscentButton.primary(
                      key: const ValueKey('promise_save_button'),
                      label: _saving
                          ? 'Saving…'
                          : isEdit
                          ? 'Save changes'
                          : 'Seal this promise',
                      expanded: true,
                      onPressed: _saving ? null : _save,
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
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.title, required this.child, this.trailing});
  final String title;
  final String? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: t.action.withValues(alpha: dark ? 0.25 : 0.14),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.action,
                      fontSize: 11,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing!,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.action,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _PromiseRangeCalendar extends StatelessWidget {
  const _PromiseRangeCalendar({
    required this.month,
    required this.start,
    required this.end,
    required this.accent,
    required this.onPrev,
    required this.onNext,
    required this.onPick,
  });

  final DateTime month;
  final DateTime start;
  final DateTime? end;
  final Color accent;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final first = DateTime(month.year, month.month, 1);
    final lead = (first.weekday - DateTime.monday) % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cellCount = ((lead + daysInMonth + 6) ~/ 7) * 7;

    bool sameDay(DateTime a, DateTime? b) =>
        b != null && a.year == b.year && a.month == b.month && a.day == b.day;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                DateFormat('MMMM yyyy').format(month),
                style: AscentTextStyles.meta.copyWith(
                  color: t.label,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onPrev,
              icon: Icon(AppIcons.arrowBackIosNew, size: 14, color: t.label),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onNext,
              icon: Icon(AppIcons.chevronRight, size: 16, color: t.label),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: AscentTextStyles.meta.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: t.labelTertiary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: cellCount,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 3,
            childAspectRatio: 1.15,
          ),
          itemBuilder: (_, i) {
            final date = DateTime(month.year, month.month, i - lead + 1);
            final inMonth = date.month == month.month;
            final isStart = sameDay(date, start);
            final isEnd = sameDay(date, end);
            final inRange =
                end != null && date.isAfter(start) && date.isBefore(end!);
            return InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => onPick(date),
              child: Container(
                decoration: BoxDecoration(
                  color: (inRange || isStart || isEnd)
                      ? accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.horizontal(
                    left: isStart ? const Radius.circular(999) : Radius.zero,
                    right: isEnd ? const Radius.circular(999) : Radius.zero,
                  ),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: (isStart || isEnd)
                      ? BoxDecoration(color: accent, shape: BoxShape.circle)
                      : null,
                  child: Text(
                    '${date.day}',
                    style: AscentTextStyles.meta.copyWith(
                      fontSize: 12.5,
                      fontWeight: (isStart || isEnd || inRange)
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: (isStart || isEnd)
                          ? t.onAction
                          : inMonth
                          ? t.label
                          : t.labelTertiary.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
