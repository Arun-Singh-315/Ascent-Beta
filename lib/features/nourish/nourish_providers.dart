import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';

final nourishDaoProvider = Provider<NourishDao>(
  (ref) => NourishDao(ref.watch(databaseProvider)),
);

final nourishHabitsProvider = StreamProvider.autoDispose<List<NourishHabit>>(
  (ref) => ref.watch(nourishDaoProvider).watchHabits(),
);

final todayNourishLogsProvider = StreamProvider.autoDispose<List<NourishLog>>((
  ref,
) {
  final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
  return ref.watch(nourishDaoProvider).watchLogsForDate(today);
});

final allNourishLogsProvider = StreamProvider.autoDispose<List<NourishLog>>(
  (ref) => ref.watch(nourishDaoProvider).watchAllLogs(),
);
