import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/habit_patterns.dart';
import 'database_provider.dart';
import 'local_day_provider.dart';
import 'settings_provider.dart';
import 'time_tracking_provider.dart';

export '../services/habit_patterns.dart';

/// To-dos the person made themselves in the last 60 days (not ones a
/// routine created), for spotting what they type and do often.
final taskSamplesProvider = FutureProvider.autoDispose<List<TaskSample>>((
  ref,
) async {
  final db = ref.watch(databaseProvider);
  final today = ref.watch(localDayProvider);
  ref.watch(todayActivitiesProvider);
  final since = today.subtract(const Duration(days: 60));
  final fromRoutines = {
    for (final o in await db.select(db.planOccurrenceTable).get())
      if (o.linkedTaskId != null) o.linkedTaskId!,
  };
  final rows =
      await (db.select(db.taskTable)..where(
            (t) =>
                t.isArchived.equals(false) &
                t.parentTaskId.isNull() &
                (t.createdAt.isBiggerOrEqualValue(since) |
                    t.plannedDate.isBiggerOrEqualValue(since)),
          ))
          .get();
  return [
    for (final t in rows)
      if (!fromRoutines.contains(t.id))
        TaskSample(
          title: t.title,
          day: t.actualCompletedDate ?? t.plannedDate ?? t.createdAt,
          at:
              t.plannedDate != null &&
                  (t.plannedDate!.hour != 0 || t.plannedDate!.minute != 0)
              ? t.plannedDate
              : null,
        ),
  ];
});

/// Up to four phrases the person types often, for capture.
final learnedPhrasesProvider = Provider.autoDispose<List<LearnedPhrase>>(
  (ref) => learnedPhrases(
    ref.watch(taskSamplesProvider).value ?? const [],
    ref.watch(localClockProvider),
  ),
);

const _dismissedKey = 'ascent_routine_suggestions_dismissed_v1';

/// Titles the person said "Not now" to in the last 30 days.
Set<String> dismissedRoutineTitles(SharedPreferences prefs, DateTime now) {
  final out = <String>{};
  for (final entry in prefs.getStringList(_dismissedKey) ?? const <String>[]) {
    final at = entry.indexOf('|');
    if (at <= 0) continue;
    final when = DateTime.tryParse(entry.substring(0, at));
    if (when != null && now.difference(when).inDays < 30) {
      out.add(entry.substring(at + 1));
    }
  }
  return out;
}

/// Hides [title]'s suggestion for 30 days.
Future<void> dismissRoutineSuggestion(
  SharedPreferences prefs,
  String title,
  DateTime now,
) async {
  final kept = [
    for (final e in prefs.getStringList(_dismissedKey) ?? const <String>[])
      if (!e.endsWith('|${normalizeTitle(title)}')) e,
  ];
  await prefs.setStringList(_dismissedKey, [
    ...kept.take(49),
    '${now.toIso8601String()}|${normalizeTitle(title)}',
  ]);
}

/// Bumped when a suggestion is dismissed so the provider recomputes.
final _routineDismissals = NotifierProvider<_Counter, int>(_Counter.new);

class _Counter extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// The one routine worth suggesting right now, or null.
final routineSuggestionProvider =
    FutureProvider.autoDispose<RoutineSuggestion?>((ref) async {
      ref.watch(_routineDismissals);
      final db = ref.watch(databaseProvider);
      final now = ref.watch(localClockProvider);
      final samples = await ref.watch(taskSamplesProvider.future);
      final routines = {
        for (final p in await (db.select(
          db.planDefinitionTable,
        )..where((p) => p.status.isIn(['active', 'paused']))).get())
          normalizeTitle(p.title),
      };
      return suggestRoutine(
        samples,
        now,
        exclude: {
          ...routines,
          ...dismissedRoutineTitles(ref.read(sharedPreferencesProvider), now),
        },
      );
    });

/// "Not now": hides this suggestion for 30 days.
Future<void> skipRoutineSuggestion(WidgetRef ref, String title) async {
  await dismissRoutineSuggestion(
    ref.read(sharedPreferencesProvider),
    title,
    DateTime.now(),
  );
  ref.read(_routineDismissals.notifier).bump();
}
