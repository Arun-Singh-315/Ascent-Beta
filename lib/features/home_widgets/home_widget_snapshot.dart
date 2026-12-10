import 'package:intl/intl.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../home/model/now_focus.dart';
import '../today/models/things_sections.dart';

/// How many rows the Today widget shows.
const homeWidgetRows = 4;

String _time(DateTime t) => DateFormat('h:mm a').format(t);

/// What the Android home-screen widgets show, as plain JSON. Built from the
/// same rules as Home (one "now", today's things, water), so the widgets
/// and the app never disagree.
Map<String, Object?> homeWidgetSnapshot({
  required List<TodayActivityItem> activities,
  required List<Reminder> reminders,
  required bool hasLiveSession,
  required int waterMl,
  required int waterGoalMl,
  required DateTime now,
}) {
  final focus = resolveNowFocus(
    activities: activities,
    reminders: reminders,
    hasLiveSession: hasLiveSession,
    now: now,
  );
  final things =
      activities
          .where((a) => isOnTodayList(a) && a.sourceType != 'medicine')
          .toList()
        ..sort((a, b) {
          final ad = a.status == TodayActivityStatus.done;
          final bd = b.status == TodayActivityStatus.done;
          if (ad != bd) return ad ? 1 : -1;
          final at = a.scheduledTime, bt = b.scheduledTime;
          if (at == null || bt == null) return at == null ? 1 : -1;
          return at.compareTo(bt);
        });
  final done = things.where((a) => a.status == TodayActivityStatus.done).length;
  final left = things.length - done;
  return {
    'day': DateFormat('yyyy-MM-dd').format(now),
    'now': _now(focus, now),
    'today': {
      'summary': things.isEmpty
          ? 'Nothing planned'
          : [
              if (left > 0) '$left left',
              if (done > 0) '$done done',
            ].join(' · '),
      'rows': [
        for (final a in things.take(homeWidgetRows))
          {
            'time': a.scheduledTime == null ? '' : _time(a.scheduledTime!),
            'title': a.title,
            'done': a.status == TodayActivityStatus.done,
          },
      ],
      'more': things.length > homeWidgetRows
          ? things.length - homeWidgetRows
          : 0,
    },
    'water': {'ml': waterMl, 'goal': waterGoalMl},
  };
}

Map<String, String> _now(NowFocus f, DateTime now) {
  switch (f.kind) {
    case NowFocusKind.session:
      return {
        'eyebrow': 'Now',
        'title': 'Focus session running',
        'meta': 'Tap to open',
        'route': '/home',
      };
    case NowFocusKind.overdueReminder:
      return {
        'eyebrow': 'Overdue',
        'title': f.reminder!.title,
        'meta': _time(f.reminder!.scheduledAt),
        'route': '/reminders?reminder=${f.reminder!.id}',
      };
    case NowFocusKind.activity:
      final a = f.activity!;
      final n = f.group.length;
      final title = n > 1 ? '$n medicines' : a.title;
      final at = a.scheduledTime;
      final next = f.next;
      return {
        'eyebrow': a.isOverdue
            ? 'Overdue'
            : f.isLater
            ? 'Up next'
            : 'Now',
        'title': title,
        'meta': [
          if (at != null) _time(at),
          if (next != null)
            'Then: ${next.title}${next.scheduledTime == null ? '' : ' · ${_time(next.scheduledTime!)}'}',
        ].join('  ·  '),
        'route': a.sourceType == 'medicine' ? '/medicine' : '/home',
      };
    case NowFocusKind.allDone:
      return {
        'eyebrow': 'All done',
        'title': 'Everything for today is done',
        'meta': 'Enjoy the time.',
        'route': '/home',
      };
    case NowFocusKind.empty:
      return {
        'eyebrow': 'Now',
        'title': 'Your day is wide open',
        'meta': 'Tap to plan your day.',
        'route': '/things',
      };
  }
}
