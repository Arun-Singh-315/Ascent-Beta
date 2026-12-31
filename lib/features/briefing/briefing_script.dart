import 'package:intl/intl.dart';

import '../../core/providers/database_provider.dart';
import '../home/model/home_day.dart';

/// The spoken briefing: short lines, most useful first, read one at a
/// time with captions. Pure, so it is easy to test.
List<String> composeBriefing({
  required HomeDay day,
  required String name,
  required String assistant,
  String? weather,
}) {
  final first = name.trim().split(RegExp(r'\s+')).first;
  final now = day.now;
  final lines = <String>[
    '${day.greeting}${first.isEmpty ? '' : ', $first'}. '
        'It’s ${DateFormat('h:mm a').format(now)}, '
        '${DateFormat('EEEE d MMMM').format(now)}.',
  ];
  if (weather != null && weather.isNotEmpty) lines.add(weather);

  // Things.
  final t = day.today;
  final left = t.pending.length;
  String plural(int n, String one, [String? many]) =>
      '$n ${n == 1 ? one : (many ?? '${one}s')}';
  if (t.total == 0 && left == 0) {
    lines.add('Your day is wide open. Nothing is planned yet.');
  } else if (left == 0) {
    lines.add(
      'Everything planned is done: ${plural(t.done, 'thing')}. Well done.',
    );
  } else {
    lines.add(
      '${plural(left, 'thing')} left today'
      '${t.done > 0 ? ', ${t.done} done' : ''}.',
    );
    if (t.overdue > 0) {
      lines.add(
        t.overdue == 1
            ? 'One of them is overdue.'
            : '${t.overdue} are overdue.',
      );
    }
    final next = _nextTimed(t.pending, now);
    if (next != null) {
      final at = next.scheduledTime!;
      final mins = at.difference(now).inMinutes;
      lines.add(
        mins <= 0
            ? 'Now: ${next.title}.'
            : mins < 60
            ? 'Next, ${next.title} in ${plural(mins, 'minute')}.'
            : 'Next, ${next.title} at ${DateFormat('h:mm a').format(at)}.',
      );
    } else if (t.pending.isNotEmpty) {
      lines.add('Up first: ${t.pending.first.title}.');
    }
  }

  // What needs you (missed doses, overdue reminders, promises).
  for (final n
      in day.needsYou
          .where(
            (n) =>
                n.kind != NeedsYouKind.overdue && n.kind != NeedsYouKind.backup,
          )
          .take(2)) {
    lines.add(switch (n.kind) {
      NeedsYouKind.missedDose => 'Care Plan: ${n.title} is due.',
      NeedsYouKind.overdueReminder => 'Reminder: ${n.title}.',
      NeedsYouKind.promiseWaiting => 'Your promise, ${n.title}, is waiting.',
      _ => '${n.title}.',
    });
  }

  // Body and focus.
  final v = day.vitals;
  if (v.waterGoalMl > 0) {
    final behind = v.waterGoalMl - v.waterMl;
    lines.add(
      behind <= 0
          ? 'Water goal reached. Nice.'
          : v.waterMl == 0
          ? 'No water logged yet. A glass now is a good start.'
          : 'Water: ${_litres(v.waterMl)} of ${_litres(v.waterGoalMl)}.',
    );
  }
  if (v.dosesTotal > 0 && v.dosesTaken < v.dosesTotal) {
    lines.add(
      'Care Plan: ${v.dosesTaken} of ${plural(v.dosesTotal, 'dose')} taken.',
    );
  }
  if (v.focusMinutes > 0) {
    lines.add('You’ve focused for ${_duration(v.focusMinutes)} today.');
  }
  lines.add('That’s your day. Tap the mic and ask me anything.');
  return [for (final l in lines) l.replaceAll('  ', ' ')];
}

TodayActivityItem? _nextTimed(List<TodayActivityItem> pending, DateTime now) {
  final timed =
      pending
          .where(
            (a) =>
                a.scheduledTime != null &&
                a.scheduledTime!.isAfter(
                  now.subtract(const Duration(hours: 1)),
                ),
          )
          .toList()
        ..sort((a, b) => a.scheduledTime!.compareTo(b.scheduledTime!));
  return timed.firstOrNull;
}

String _litres(int ml) {
  final l = ml / 1000;
  return l == l.roundToDouble()
      ? '${l.round()} ${l.round() == 1 ? 'litre' : 'litres'}'
      : '${l.toStringAsFixed(1)} litres';
}

String _duration(int minutes) => minutes < 60
    ? '$minutes ${minutes == 1 ? 'minute' : 'minutes'}'
    : '${minutes ~/ 60} hour${minutes ~/ 60 == 1 ? '' : 's'}'
          '${minutes % 60 == 0 ? '' : ' ${minutes % 60} minutes'}';
