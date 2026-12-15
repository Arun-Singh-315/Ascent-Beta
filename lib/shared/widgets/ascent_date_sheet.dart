import '../../core/services/haptics.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import 'app_chip.dart';
import 'ascent_button.dart';
import 'ascent_sheet.dart';

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// Ascent's date picker: a centred panel with one-tap picks (Today,
/// Tomorrow, This weekend, Next week), the month calendar and Cancel /
/// Done buttons. Same arguments as Material's `showDatePicker`, so callers
/// switch by name.
Future<DateTime?> showAscentDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
  bool quickPicks = true,
}) {
  FocusScope.of(context).unfocus();
  return showAscentSheet<DateTime>(
    context: context,
    builder: (_) => _DatePanel(
      initial: initialDate,
      first: _d(firstDate),
      last: _d(lastDate),
      title: helpText,
      quickPicks: quickPicks,
    ),
  );
}

/// Ascent's time picker: quick picks (Morning, Noon, Evening, Night, In 1
/// hour), an iOS-style wheel and Cancel / Done. Same arguments as Material's
/// `showTimePicker`.
Future<TimeOfDay?> showAscentTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String? helpText,

  /// 1 where the exact minute matters (medicine).
  int minuteStep = 5,
}) {
  FocusScope.of(context).unfocus();
  return showAscentSheet<TimeOfDay>(
    context: context,
    builder: (_) => _TimePanel(
      initial: initialTime,
      title: helpText,
      minuteStep: minuteStep,
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.onDone});
  final String title;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Row(
        children: [
          AscentButton.ghost(
            key: const ValueKey('date_sheet_cancel'),
            label: 'Cancel',
            compact: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
          ),
          AscentButton.primary(
            key: const ValueKey('date_sheet_done'),
            label: 'Done',
            compact: true,
            onPressed: onDone,
          ),
        ],
      ),
    );
  }
}

class _DatePanel extends StatefulWidget {
  const _DatePanel({
    required this.initial,
    required this.first,
    required this.last,
    this.title,
    this.quickPicks = true,
  });
  final DateTime initial, first, last;
  final String? title;

  /// Today / Tomorrow / weekend chips; off for far dates (a birthday).
  final bool quickPicks;

  @override
  State<_DatePanel> createState() => _DatePanelState();
}

class _DatePanelState extends State<_DatePanel> {
  late DateTime _day = _clamp(_d(widget.initial));
  int _calendarKey = 0;

  DateTime _clamp(DateTime d) => d.isBefore(widget.first)
      ? widget.first
      : d.isAfter(widget.last)
      ? widget.last
      : d;

  bool _ok(DateTime d) => !d.isBefore(widget.first) && !d.isAfter(widget.last);

  @override
  Widget build(BuildContext context) {
    final today = _d(DateTime.now());
    final saturday = today.add(
      Duration(days: (DateTime.saturday - today.weekday) % 7),
    );
    final monday = today.add(Duration(days: 8 - today.weekday));
    final quick = <(String, DateTime)>[
      ('Today', today),
      ('Tomorrow', today.add(const Duration(days: 1))),
      ('This weekend', saturday),
      ('Next week', monday),
    ].where((q) => widget.quickPicks && _ok(q.$2)).toList();
    void pick(DateTime d) {
      AscentHaptics.selectionClick();
      setState(() {
        _day = d;
        _calendarKey++;
      });
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: widget.title ?? 'Pick a day',
          onDone: () => Navigator.of(context).pop(_day),
        ),
        if (quick.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, d) in quick)
                  AppChip(
                    key: ValueKey('date_quick_$label'),
                    label: label,
                    isSelected: d == _day,
                    onTap: () => pick(d),
                  ),
              ],
            ),
          ),
        CalendarDatePicker(
          key: ValueKey(_calendarKey),
          initialDate: _day,
          firstDate: widget.first,
          lastDate: widget.last,
          onDateChanged: (d) => setState(() => _day = _d(d)),
        ),
      ],
    );
  }
}

class _TimePanel extends StatefulWidget {
  const _TimePanel({
    required this.initial,
    this.title,
    required this.minuteStep,
  });
  final int minuteStep;
  final TimeOfDay initial;
  final String? title;

  @override
  State<_TimePanel> createState() => _TimePanelState();
}

class _TimePanelState extends State<_TimePanel> {
  late TimeOfDay _time = widget.initial;
  int _wheelKey = 0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final inHour = TimeOfDay.fromDateTime(
      DateTime.now().add(const Duration(hours: 1)),
    );
    final quick = <(String, TimeOfDay)>[
      ('Morning 9', const TimeOfDay(hour: 9, minute: 0)),
      ('Noon', const TimeOfDay(hour: 12, minute: 0)),
      ('Evening 6', const TimeOfDay(hour: 18, minute: 0)),
      ('Night 9', const TimeOfDay(hour: 21, minute: 0)),
      ('In 1 hour', TimeOfDay(hour: inHour.hour, minute: 0)),
    ];
    final now = DateTime.now();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: widget.title ?? 'Pick a time',
          onDone: () => Navigator.of(context).pop(_time),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, v) in quick)
                AppChip(
                  key: ValueKey('time_quick_$label'),
                  label: label,
                  isSelected: v == _time,
                  onTap: () {
                    AscentHaptics.selectionClick();
                    setState(() {
                      _time = v;
                      _wheelKey++;
                    });
                  },
                ),
            ],
          ),
        ),
        SizedBox(
          height: 180,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: AscentTextStyles.value.copyWith(
                  color: t.label,
                ),
              ),
            ),
            child: CupertinoDatePicker(
              key: ValueKey(_wheelKey),
              mode: CupertinoDatePickerMode.time,
              use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
              minuteInterval: widget.minuteStep,
              initialDateTime: DateTime(
                now.year,
                now.month,
                now.day,
                _time.hour,
                _time.minute - _time.minute % widget.minuteStep,
              ),
              onDateTimeChanged: (d) =>
                  setState(() => _time = TimeOfDay.fromDateTime(d)),
            ),
          ),
        ),
      ],
    );
  }
}
