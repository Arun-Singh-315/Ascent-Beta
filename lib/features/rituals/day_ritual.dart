import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../today/models/things_sections.dart';

/// The two small daily rituals: hear your day in the morning, close it out
/// in the evening.
enum DayRitual { morningBrief, eveningReview }

const ritualBriefKey = 'ritual_brief_day_v1';
const ritualReviewKey = 'ritual_review_day_v1';

String ritualDay(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Which ritual Home offers at [now], if any. Morning is 5–12, evening
/// 18–24; each shows until it is opened or dismissed that day.
DayRitual? dayRitualAt(
  DateTime now, {
  String? briefedDay,
  String? reviewedDay,
}) {
  final today = ritualDay(now);
  if (now.hour >= 5 && now.hour < 12 && briefedDay != today) {
    return DayRitual.morningBrief;
  }
  if (now.hour >= 18 && reviewedDay != today) return DayRitual.eveningReview;
  return null;
}

/// Bumped when a ritual is opened or dismissed, so Home updates.
final ritualSeenProvider = NotifierProvider<RitualSeen, int>(RitualSeen.new);

class RitualSeen extends Notifier<int> {
  @override
  int build() => 0;

  void mark(DayRitual r) {
    ref
        .read(sharedPreferencesProvider)
        .setString(
          r == DayRitual.morningBrief ? ritualBriefKey : ritualReviewKey,
          ritualDay(DateTime.now()),
        );
    state++;
  }
}

/// The ritual Home shows right now.
final dayRitualProvider = Provider.autoDispose<DayRitual?>((ref) {
  ref.watch(ritualSeenProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  return dayRitualAt(
    DateTime.now(),
    briefedDay: prefs.getString(ritualBriefKey),
    reviewedDay: prefs.getString(ritualReviewKey),
  );
});

/// Today's things split for the evening review: what got done, and what is
/// still open (doses and daily routines are not carried over).
({List<TodayActivityItem> done, List<TodayActivityItem> open}) reviewOf(
  List<TodayActivityItem> items,
) {
  final things = items
      .where((a) => isOnTodayList(a) && a.sourceType != 'medicine')
      .toList();
  return (
    done: [
      for (final a in things)
        if (a.status == TodayActivityStatus.done) a,
    ],
    open: [
      for (final a in things)
        if (a.status != TodayActivityStatus.done &&
            a.linkedTaskId != null &&
            !a.isDailyStanding)
          a,
    ],
  );
}
