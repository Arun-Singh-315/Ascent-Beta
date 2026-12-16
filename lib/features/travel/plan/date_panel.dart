import 'package:flutter/material.dart';

import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_date_sheet.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../booking/travel_look.dart';
import 'plan_look.dart';

/// When to go and for how long.
Future<({DateTime start, int days})?> pickTripDates(
  BuildContext context, {
  required DateTime start,
  required int days,
}) => showAscentSheet<({DateTime start, int days})>(
  context: context,
  builder: (_) => _DatesPanel(start: start, days: days),
);

class _DatesPanel extends StatefulWidget {
  const _DatesPanel({required this.start, required this.days});
  final DateTime start;
  final int days;
  @override
  State<_DatesPanel> createState() => _DatesPanelState();
}

class _DatesPanelState extends State<_DatesPanel> {
  late var _start = widget.start;
  late var _days = widget.days;

  void _step(int by) {
    AscentHaptics.selectionClick();
    setState(() => _days = (_days + by).clamp(1, 45));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final end = DateTime(_start.year, _start.month, _start.day + _days - 1);
    Widget round(String key, String label, IconData icon, int by) => IconButton(
      key: ValueKey(key),
      tooltip: label,
      onPressed: () => _step(by),
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      style: IconButton.styleFrom(
        backgroundColor: p.leafTint,
        foregroundColor: p.leafInk,
      ),
      icon: Icon(icon, size: 20),
    );
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('When are you going?', style: travelHead(context, size: 22)),
          const SizedBox(height: 8),
          TravelRow(
            key: const ValueKey('dates_start'),
            leading: const TravelIcon(
              AppIcons.calendarMonth,
              tone: TravelTone.sky,
            ),
            label: 'Leave on',
            title: planDay.format(_start),
            end: const TravelArrow(),
            onTap: () async {
              final now = DateTime.now();
              final d = await showAscentDatePicker(
                context: context,
                initialDate: _start,
                firstDate: _start.isBefore(now) ? _start : now,
                lastDate: DateTime(now.year + 2, now.month, now.day),
              );
              if (d != null && mounted) setState(() => _start = d);
            },
          ),
          TravelRow(
            leading: const TravelIcon(AppIcons.luggage, tone: TravelTone.honey),
            label: 'For',
            title: countOf(_days, 'day'),
            sub: 'Back on ${planDay.format(end)}',
            line: false,
            end: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                round('dates_less', 'One day less', AppIcons.remove, -1),
                const SizedBox(width: 8),
                round('dates_more', 'One day more', AppIcons.add, 1),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TravelButtons([
            TravelButton(
              'Cancel',
              look: TravelButtonLook.honey,
              onTap: () => Navigator.of(context).pop(),
            ),
            TravelButton(
              'Done',
              key: const ValueKey('dates_done'),
              onTap: () =>
                  Navigator.of(context).pop((start: _start, days: _days)),
            ),
          ]),
        ],
      ),
    );
  }
}
