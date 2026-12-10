part of '../app_database.dart';

class _DeletedTaskTree {
  _DeletedTaskTree(this.tasks, this.reminders, this.links, this.sessions);
  final List<Task> tasks;
  final List<Reminder> reminders;
  final List<ThoughtReminderLink> links;
  final List<TimeSession> sessions;
}

/// A single-use receipt for reversing only the completion that created it.
class TaskCompletionUndo {
  TaskCompletionUndo._(
    this.task,
    this.completedAt,
    this.reminders,
    this.occurrence,
  );
  final Task task;
  final DateTime completedAt;
  final List<Reminder> reminders;
  final PlanOccurrence? occurrence;
  bool _used = false;
}

@DriftAccessor(tables: [TaskTable])
class TaskDao extends DatabaseAccessor<AppDatabase> with _$TaskDaoMixin {
  TaskDao(super.db);
  final _deletedTrees = <int, _DeletedTaskTree>{};
  void clearDeletionUndo() {
    _deletedTrees.clear();
    _archivedReminders.clear();
    _archivedChildren.clear();
  }

  // ---------------------------------------------------------------------------
  // Watch helpers
  // ---------------------------------------------------------------------------

  /// Stream of all tasks ordered by plannedDate asc, then createdAt asc.
  Stream<List<Task>> watchAllTasks() =>
      (select(taskTable)
            ..where((t) => t.isArchived.equals(false))
            ..orderBy([
              (t) => OrderingTerm.asc(t.plannedDate),
              (t) => OrderingTerm.asc(t.createdAt),
            ]))
          .watch();

  /// Stream of tasks for today.
  Stream<List<Task>> watchTodayTasks() => watchTasksByDate(DateTime.now());

  /// Stream of tasks whose [plannedDate] falls on [date] (same calendar day).
  Stream<List<Task>> watchTasksByDate(DateTime date) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return (select(taskTable)
          ..where(
            (t) =>
                t.isArchived.equals(false) &
                ((t.plannedDate.isBiggerOrEqualValue(dayStart) &
                        t.plannedDate.isSmallerThanValue(dayEnd)) |
                    t.isDailyStanding.equals(true)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch();
  }

  /// Stream of tasks that are overdue:
  /// plannedDate is before today AND actualCompletedDate IS NULL.
  Stream<List<Task>> watchOverdueTasks() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return (select(taskTable)
          ..where(
            (t) =>
                t.isArchived.equals(false) &
                t.isDailyStanding.equals(false) &
                t.plannedDate.isSmallerThanValue(todayStart) &
                t.actualCompletedDate.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.plannedDate)]))
        .watch();
  }

  Expression<bool> _visibleToday(TaskTable t, DateTime start, DateTime end) =>
      t.isArchived.equals(false) &
      ((t.actualCompletedDate.isBiggerOrEqualValue(start) &
              t.actualCompletedDate.isSmallerThanValue(end)) |
          (t.actualCompletedDate.isNull() &
              (t.plannedDate.isNull() |
                  t.plannedDate.isSmallerThanValue(end))) |
          t.isDailyStanding.equals(true));

  Stream<List<Task>> watchTodayAndOverdueTasks([DateTime? date]) {
    final now = date ?? DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return (select(taskTable)
          ..where(
            (t) => _visibleToday(
              t,
              start,
              DateTime(start.year, start.month, start.day + 1),
            ),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.plannedDate),
            (t) => OrderingTerm.asc(t.createdAt),
          ]))
        .watch();
  }

  Future<List<Task>> getTodayAndOverdueTasks([DateTime? date]) {
    final now = date ?? DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return (select(taskTable)..where(
          (t) => _visibleToday(
            t,
            start,
            DateTime(start.year, start.month, start.day + 1),
          ),
        ))
        .get();
  }

  final _archivedReminders = <int, List<Reminder>>{};
  final _archivedChildren = <int, List<int>>{};
  Future<void> archiveTask(int id) => db.transaction(() async {
    final protection = await getTaskProtection(id);
    if (protection != null) throw PlanChildProtectionException(protection);
    final running =
        await (db.select(db.timeSessionTable)..where(
              (s) =>
                  s.linkedTaskId.equals(id) &
                  s.status.isIn(['running', 'paused']),
            ))
            .get();
    if (running.isNotEmpty) {
      throw StateError('Finish or cancel the active session before archiving.');
    }
    final children =
        await (select(taskTable)..where(
              (t) => t.parentTaskId.equals(id) & t.isArchived.equals(false),
            ))
            .get();
    _archivedChildren[id] = children.map((t) => t.id).toList();
    for (final child in children) {
      await archiveTask(child.id);
    }
    final reminders = await db.reminderDao.getRemindersByTaskId(id);
    _archivedReminders[id] = reminders;
    await (update(taskTable)..where((t) => t.id.equals(id))).write(
      const TaskTableCompanion(isArchived: Value(true)),
    );
    await (db.update(
      db.reminderTable,
    )..where((r) => r.linkedTaskId.equals(id))).write(
      const ReminderTableCompanion(
        isActive: Value(false),
        alertSyncPending: Value(true),
      ),
    );
  });

  Future<bool> restoreArchivedTask(int id) => db.transaction(() async {
    final task = await getTaskById(id);
    if (task == null || !task.isArchived) return false;
    await (update(taskTable)..where((t) => t.id.equals(id))).write(
      const TaskTableCompanion(isArchived: Value(false)),
    );
    for (final childId in _archivedChildren.remove(id) ?? <int>[]) {
      await restoreArchivedTask(childId);
    }
    for (final reminder in _archivedReminders.remove(id) ?? <Reminder>[]) {
      await (db.update(
        db.reminderTable,
      )..where((r) => r.id.equals(reminder.id))).write(
        ReminderTableCompanion(
          isActive: Value(
            reminder.isActive &&
                task.actualCompletedDate == null &&
                reminder.scheduledAt.isAfter(DateTime.now()),
          ),
          alertSyncPending: const Value(true),
        ),
      );
    }
    return true;
  });

  /// Stream of incomplete tasks due within the next [days] calendar days.
  Stream<List<Task>> watchUpcomingTasks(int days) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final windowEnd = todayStart.add(Duration(days: days));
    return (select(taskTable)
          ..where(
            (t) =>
                t.isArchived.equals(false) &
                t.plannedDate.isBiggerOrEqualValue(todayStart) &
                t.plannedDate.isSmallerThanValue(windowEnd) &
                t.actualCompletedDate.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.plannedDate)]))
        .watch();
  }

  /// Stream of tasks belonging to [seriesId], ordered by seriesItemIndex asc.
  Stream<List<Task>> watchTasksBySeries(int seriesId) =>
      (select(taskTable)
            ..where(
              (t) => t.seriesId.equals(seriesId) & t.isArchived.equals(false),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.seriesItemIndex)]))
          .watch();

  /// Stream of tasks linked to a study phase, ordered by plannedDate.
  Stream<List<Task>> watchTasksForPhase(int phaseId) =>
      (select(taskTable)
            ..where(
              (t) =>
                  t.linkedPhaseId.equals(phaseId) & t.isArchived.equals(false),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.plannedDate)]))
          .watch();

  /// Stream of tasks linked to an application, ordered by plannedDate.
  Stream<List<Task>> watchTasksForApplication(int applicationId) =>
      (select(taskTable)
            ..where(
              (t) =>
                  t.linkedApplicationId.equals(applicationId) &
                  t.isArchived.equals(false),
            )
            ..orderBy([
              (t) => OrderingTerm.asc(t.actualCompletedDate),
              (t) => OrderingTerm.asc(t.plannedDate),
              (t) => OrderingTerm.asc(t.createdAt),
            ]))
          .watch();

  // ---------------------------------------------------------------------------
  // Single-fetch queries
  // ---------------------------------------------------------------------------

  /// Returns the task with the given [id], or null if it doesn't exist.
  Future<Task?> getTaskById(int id) =>
      (select(taskTable)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Returns the Todo created for a Mindspace Promise, if it still exists.
  Future<Task?> getTaskLinkedToThought(int thoughtId) =>
      (select(taskTable)
            ..where((t) => t.linkedThoughtId.equals(thoughtId))
            ..limit(1))
          .getSingleOrNull();

  /// Returns the task with the highest [seriesItemIndex] in [seriesId].
  /// Useful when auto-generating the next item in a series.
  Future<Task?> getLastSeriesItem(int seriesId) =>
      (select(taskTable)
            ..where((t) => t.seriesId.equals(seriesId))
            ..orderBy([(t) => OrderingTerm.desc(t.seriesItemIndex)])
            ..limit(1))
          .getSingleOrNull();

  /// Count of completed tasks (actualCompletedDate IS NOT NULL) for [phaseId].
  Future<int> getCompletedTaskCountForPhase(int phaseId) async {
    final count = taskTable.id.count();
    final query = selectOnly(taskTable)
      ..addColumns([count])
      ..where(
        taskTable.linkedPhaseId.equals(phaseId) &
            taskTable.actualCompletedDate.isNotNull(),
      );
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Total task count for [phaseId] (completed + incomplete).
  Future<int> getTotalTaskCountForPhase(int phaseId) async {
    final count = taskTable.id.count();
    final query = selectOnly(taskTable)
      ..addColumns([count])
      ..where(taskTable.linkedPhaseId.equals(phaseId));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Inserts a new task and returns the generated id.
  Future<int> insertTask(TaskTableCompanion companion) async {
    if (!companion.linkedThoughtId.present) {
      final markers = RegExp(
        r'(?:^|[ •])thought_id:(\d+)(?=\s|•|$)',
      ).allMatches(companion.notes.value ?? '').toList();
      if (markers.length == 1) {
        final id = int.parse(markers.single.group(1)!);
        if (await db.thoughtDao.getThoughtById(id) != null &&
            await getTaskLinkedToThought(id) == null) {
          companion = companion.copyWith(linkedThoughtId: Value(id));
        }
      }
    }
    return into(taskTable).insert(companion);
  }

  /// Type/target edits cannot mutate live timers or rewrite completed work.
  Future<String?> activityTypeChangeError(int id, int? minutes) async {
    final task = await getTaskById(id);
    if (task == null) return 'This activity no longer exists.';
    if (task.estimatedMinutes == minutes) return null;
    if (minutes != null && minutes != -1 && (minutes < 1 || minutes > 1440)) {
      return 'Choose a timer from 1 to 1440 minutes.';
    }
    if (task.actualCompletedDate != null) {
      return 'Completed activities keep their original type.';
    }
    if (task.learningCourseId != null || task.learningLectureId != null) {
      return 'Course lectures keep their learning timer. Edit them in Learning.';
    }
    final sessions = await (select(
      db.timeSessionTable,
    )..where((s) => s.linkedTaskId.equals(id))).get();
    if (sessions.any((s) => s.status == 'running' || s.status == 'paused')) {
      return 'End the running or paused timer before changing its type or target.';
    }
    if (minutes != null && minutes > 0) {
      final logged = sessions
          .where((s) => s.status == 'completed')
          .fold<int>(0, (sum, s) => sum + s.durationSeconds);
      if (minutes * 60 <= logged || minutes <= (task.actualMinutes ?? 0)) {
        return 'Choose a timer longer than the time already logged.';
      }
    }
    return null;
  }

  /// Updates the task identified by [companion.id].
  /// Returns true if exactly one row was affected.
  Future<bool> updateTask(TaskTableCompanion companion) async {
    if (!companion.id.present) return false;
    return db.transaction(() async {
      final task = await getTaskById(companion.id.value);
      if (task == null) return false;
      if (companion.estimatedMinutes.present &&
          await activityTypeChangeError(
                task.id,
                companion.estimatedMinutes.value,
              ) !=
              null) {
        return false;
      }
      if (companion.actualCompletedDate.present) {
        if (companion.actualCompletedDate.value == null) {
          if (task.actualCompletedDate != null) return false;
        } else {
          // A field edit cannot remove the duration requirement and complete
          // the same task, or bypass an unfinished checklist.
          if (task.learningCourseId != null ||
              _isTimeBound(task) ||
              (companion.estimatedMinutes.present &&
                  (companion.estimatedMinutes.value ?? 0) > 0)) {
            return false;
          }
          final children = await (select(
            taskTable,
          )..where((t) => t.parentTaskId.equals(task.id))).get();
          if (children.any((t) => t.actualCompletedDate == null)) return false;
          if (task.actualCompletedDate == null) await _writeCompletedTask(task);
          companion = companion.copyWith(
            actualCompletedDate: const Value.absent(),
          );
        }
      }
      final rowsAffected = await (update(
        taskTable,
      )..where((t) => t.id.equals(companion.id.value))).write(companion);
      return rowsAffected == 1;
    });
  }

  bool _isTimeBound(Task task) =>
      task.estimatedMinutes != null && task.estimatedMinutes! > 0;

  /// Marks a task as complete by setting [actualCompletedDate] and
  /// [updatedAt] to the current time, and cascades completion to linked thoughts.
  Future<bool> markComplete(int id) => db.transaction(() async {
    final task = await getTaskById(id);
    if (task == null || task.learningCourseId != null || _isTimeBound(task)) {
      return false;
    }
    final children = await (select(
      taskTable,
    )..where((t) => t.parentTaskId.equals(id))).get();
    if (children.any((t) => t.actualCompletedDate == null)) return false;
    if (task.actualCompletedDate != null) {
      if (task.isDailyStanding) {
        final now = DateTime.now();
        final comp = task.actualCompletedDate!;
        final doneToday =
            comp.year == now.year &&
            comp.month == now.month &&
            comp.day == now.day;
        if (doneToday) return true;
      } else {
        return true;
      }
    }
    await _writeCompletedTask(task);
    return true;
  });

  /// Completes a timed task only when its required focus duration has elapsed.
  Future<bool> completeTimedTaskAfterFocus(int id) => db.transaction(() async {
    final task = await getTaskById(id);
    final targetMinutes = task?.estimatedMinutes;
    if (task == null ||
        task.learningCourseId != null ||
        targetMinutes == null ||
        targetMinutes <= 0) {
      return false;
    }
    final completedSessions =
        await (db.select(db.timeSessionTable)..where(
              (session) =>
                  session.linkedTaskId.equals(id) &
                  session.status.equals('completed'),
            ))
            .get();
    final loggedSeconds = completedSessions.fold<int>(
      0,
      (total, session) => total + session.durationSeconds,
    );
    if (loggedSeconds < targetMinutes * 60) return false;
    if (task.actualCompletedDate != null) return true;
    final children = await (select(
      taskTable,
    )..where((t) => t.parentTaskId.equals(id))).get();
    if (children.any((t) => t.actualCompletedDate == null)) return false;
    await _writeCompletedTask(task);
    return true;
  });

  /// The catalog is the only source of eligibility for a converted lecture.
  Future<bool> completeTaskForLecture(int id) => db.transaction(() async {
    final task = await getTaskById(id);
    if (task == null ||
        task.learningCourseId == null ||
        task.learningLectureId == null) {
      return false;
    }
    if (task.actualCompletedDate != null) return true;
    final course = await db.courseDao.getCourseById(task.learningCourseId!);
    if (course == null) return false;
    final modules = jsonDecode(course.modulesJson) as List;
    Map? lecture;
    for (final module in modules) {
      for (final value in (module as Map)['lectures'] as List) {
        if ((value as Map)['id'] == task.learningLectureId) lecture = value;
      }
    }
    if (lecture == null || lecture['isCompleted'] != true) return false;
    final duration = (lecture['durationSeconds'] as num?)?.toInt() ?? 0;
    final study = (lecture['studySeconds'] as num?)?.toInt() ?? 0;
    final threshold = lecture['completionThresholdPercent'] == 50 ? 50 : 100;
    if (duration <= 0 || study < (duration * threshold / 100).ceil()) {
      return false;
    }
    final children = await (select(
      taskTable,
    )..where((t) => t.parentTaskId.equals(id))).get();
    if (children.any((t) => t.actualCompletedDate == null)) return false;
    await _writeCompletedTask(task);
    return true;
  });

  Future<void> _writeCompletedTask(Task task) async {
    final id = task.id;
    final now = DateTime.now();
    await (update(taskTable)..where((t) => t.id.equals(id))).write(
      TaskTableCompanion(
        actualCompletedDate: Value(now),
        updatedAt: Value(now),
      ),
    );

    if (task.linkedThoughtId != null) {
      await db.thoughtDao.setCompleted(task.linkedThoughtId!, true);
    }
    await db.medicineDao.syncDoseFromTask(id, true);

    // Completing a task ends its linked reminder schedule, including promise
    // reminders, so a fulfilled commitment cannot keep generating alerts.
    final reminders = await db.reminderDao.getRemindersByTaskId(id);
    if (reminders.isNotEmpty) {
      await (db.update(
        db.reminderTable,
      )..where((r) => r.linkedTaskId.equals(id))).write(
        const ReminderTableCompanion(
          isActive: Value(false),
          alertSyncPending: Value(true),
        ),
      );
    }

    final occ = await db.planDao.getOccurrenceByTaskId(id);
    if (occ != null) {
      await db.planDao.updateOccurrence(
        PlanOccurrenceTableCompanion(
          id: Value(occ.id),
          outcome: const Value('done'),
          completedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    }
  }

  /// Completes through the normal proof checks and returns a brief Undo receipt.
  Future<TaskCompletionUndo?> completeWithUndo(int id) =>
      db.transaction(() async {
        final before = await getTaskById(id);
        if (before == null ||
            before.learningCourseId != null ||
            _isTimeBound(before)) {
          return null;
        }
        if (before.actualCompletedDate != null && !before.isDailyStanding) {
          return null;
        }
        final reminders = await db.reminderDao.getRemindersByTaskId(id);
        final occurrence = await db.planDao.getOccurrenceByTaskId(id);
        await toggleTaskCompletion(id, true);
        final after = await getTaskById(id);
        if (after?.actualCompletedDate == null ||
            after!.actualCompletedDate == before.actualCompletedDate) {
          return null;
        }
        return TaskCompletionUndo._(
          before,
          after.actualCompletedDate!,
          reminders,
          occurrence,
        );
      });

  Future<bool> undoCompletion(TaskCompletionUndo receipt) =>
      db.transaction(() async {
        if (receipt._used ||
            DateTime.now().difference(receipt.completedAt) >
                const Duration(seconds: 15)) {
          return false;
        }
        final task = await getTaskById(receipt.task.id);
        if (task == null ||
            task.actualCompletedDate != receipt.completedAt ||
            task.isArchived ||
            task.learningCourseId != null ||
            _isTimeBound(task)) {
          return false;
        }
        if (task.parentTaskId != null) {
          final parent = await getTaskById(task.parentTaskId!);
          if (parent?.actualCompletedDate != null) return false;
        }
        await _writeIncompleteTask(task);
        // A daily standing task may have had a previous day's completion.
        if (receipt.task.actualCompletedDate != null) {
          await (update(taskTable)..where((t) => t.id.equals(task.id))).write(
            TaskTableCompanion(
              actualCompletedDate: Value(receipt.task.actualCompletedDate),
            ),
          );
        }
        await db.medicineDao.syncDoseFromTask(task.id, false);
        final occurrence = await db.planDao.getOccurrenceByTaskId(task.id);
        if (occurrence != null) {
          await db.planDao.updateOccurrence(
            PlanOccurrenceTableCompanion(
              id: Value(occurrence.id),
              outcome: Value(receipt.occurrence?.outcome ?? 'scheduled'),
              completedAt: Value(receipt.occurrence?.completedAt),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
        for (final original in receipt.reminders.where((r) => r.isActive)) {
          final current = await db.reminderDao.getReminderById(original.id);
          if (current == null ||
              current.isActive ||
              current.title != original.title ||
              current.scheduledAt != original.scheduledAt ||
              current.alarmEnabled != original.alarmEnabled) {
            continue;
          }
          await (db.update(
            db.reminderTable,
          )..where((r) => r.id.equals(original.id))).write(
            const ReminderTableCompanion(
              isActive: Value(true),
              alertSyncPending: Value(true),
            ),
          );
        }
        receipt._used = true;
        return true;
      });

  /// Moves a standalone activity and its active linked alerts atomically.
  /// Device effects are retried by the existing pending-reminder synchronizer.
  Future<bool> moveToDay(int id, DateTime day) => db.transaction(() async {
    final task = await getTaskById(id);
    if (task == null ||
        task.isArchived ||
        task.actualCompletedDate != null ||
        await getTaskProtection(id) != null) {
      return false;
    }
    final old = task.plannedDate;
    final planned = DateTime(
      day.year,
      day.month,
      day.day,
      old?.hour ?? 0,
      old?.minute ?? 0,
    );
    final changed = await updateTask(
      TaskTableCompanion(
        id: Value(id),
        plannedDate: Value(planned),
        updatedAt: Value(DateTime.now()),
      ),
    );
    if (!changed) return false;
    final reminders = await db.reminderDao.getRemindersByTaskId(id);
    for (final reminder in reminders.where((r) => r.isActive)) {
      final at = reminder.scheduledAt;
      final anchor = old ?? at;
      final offset = DateTime.utc(
        at.year,
        at.month,
        at.day,
      ).difference(DateTime.utc(anchor.year, anchor.month, anchor.day)).inDays;
      await (db.update(
        db.reminderTable,
      )..where((r) => r.id.equals(reminder.id))).write(
        ReminderTableCompanion(
          scheduledAt: Value(
            DateTime(
              day.year,
              day.month,
              day.day + offset,
              at.hour,
              at.minute,
              at.second,
              at.millisecond,
              at.microsecond,
            ),
          ),
          alertSyncPending: const Value(true),
        ),
      );
    }
    return true;
  });

  /// Moves several dated activities to [day] in one transaction, keeping each
  /// one's time of day and shifting its reminders (see [moveToDay]).
  ///
  /// Undated (anytime), daily-standing, completed and plan-protected tasks are
  /// skipped. Returns the original planned date of every task that moved, so
  /// the caller can offer Undo with [restorePlannedDays].
  Future<Map<int, DateTime>> moveManyToDay(Iterable<int> ids, DateTime day) =>
      db.transaction(() async {
        final moved = <int, DateTime>{};
        for (final id in ids.toSet()) {
          final task = await getTaskById(id);
          final original = task?.plannedDate;
          if (task == null || original == null || task.isDailyStanding) {
            continue;
          }
          if (await moveToDay(id, day)) moved[id] = original;
        }
        return moved;
      });

  /// "Let go": moves open, dated to-dos to Someday (no date) in one
  /// transaction. Daily, finished, archived and plan-protected ones are
  /// skipped. Returns each moved task's original date for
  /// [restoreExactDates].
  Future<Map<int, DateTime>> letGoMany(Iterable<int> ids) =>
      db.transaction(() async {
        final moved = <int, DateTime>{};
        for (final id in ids.toSet()) {
          final task = await getTaskById(id);
          final original = task?.plannedDate;
          if (task == null ||
              original == null ||
              task.isDailyStanding ||
              task.isArchived ||
              task.actualCompletedDate != null ||
              await getTaskProtection(id) != null) {
            continue;
          }
          await updateTask(
            TaskTableCompanion(
              id: Value(id),
              plannedDate: const Value(null),
              updatedAt: Value(DateTime.now()),
            ),
          );
          moved[id] = original;
        }
        return moved;
      });

  /// Undo for [letGoMany]: puts back each task's exact date and time.
  Future<void> restoreExactDates(Map<int, DateTime> original) =>
      db.transaction(() async {
        for (final e in original.entries) {
          await updateTask(
            TaskTableCompanion(
              id: Value(e.key),
              plannedDate: Value(e.value),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      });

  /// Undo for [moveManyToDay]: puts each task (and its reminders) back on its
  /// original day and time.
  Future<void> restorePlannedDays(Map<int, DateTime> original) =>
      db.transaction(() async {
        for (final entry in original.entries) {
          await moveToDay(entry.key, entry.value);
        }
      });

  /// Moves each task to an exact time (the buddy's re-plan), shifting its
  /// active reminders by the same amount. Completed, archived and
  /// plan-protected tasks are skipped. Returns the original times of those
  /// that moved; passing them back here is the Undo.
  Future<Map<int, DateTime>> rescheduleMany(Map<int, DateTime> to) =>
      db.transaction(() async {
        final moved = <int, DateTime>{};
        for (final e in to.entries) {
          final task = await getTaskById(e.key);
          final old = task?.plannedDate;
          if (task == null ||
              old == null ||
              task.isArchived ||
              task.actualCompletedDate != null ||
              await getTaskProtection(e.key) != null) {
            continue;
          }
          final delta = e.value.difference(old);
          await updateTask(
            TaskTableCompanion(
              id: Value(e.key),
              plannedDate: Value(e.value),
              updatedAt: Value(DateTime.now()),
            ),
          );
          final reminders = await db.reminderDao.getRemindersByTaskId(e.key);
          for (final r in reminders.where((r) => r.isActive)) {
            await (db.update(
              db.reminderTable,
            )..where((x) => x.id.equals(r.id))).write(
              ReminderTableCompanion(
                scheduledAt: Value(r.scheduledAt.add(delta)),
                alertSyncPending: const Value(true),
              ),
            );
          }
          moved[e.key] = old;
        }
        return moved;
      });

  /// Completed tasks stay sealed; use the explicit medicine-dose sync method
  /// for the linked medical task lifecycle.
  Future<bool> markIncomplete(int id) async {
    final task = await getTaskById(id);
    if (task == null ||
        (task.actualCompletedDate != null && !task.isDailyStanding)) {
      return false;
    }
    await _writeIncompleteTask(task);
    return true;
  }

  /// Synchronizes a task from its linked medicine dose.
  Future<bool> syncCompletionFromMedicineDose(
    int id, {
    required bool completed,
  }) async {
    final linkedDose = await (db.select(
      db.medicineLogTable,
    )..where((dose) => dose.linkedTaskId.equals(id))).getSingleOrNull();
    final task = await getTaskById(id);
    if (task?.learningCourseId != null) return false;
    if (linkedDose == null || task == null || linkedDose.isTaken != completed) {
      return false;
    }

    if (completed) {
      if (_isTimeBound(task)) return false;
      final children = await (select(
        taskTable,
      )..where((t) => t.parentTaskId.equals(id))).get();
      if (children.any((t) => t.actualCompletedDate == null)) return false;
      await _writeCompletedTask(task);
    } else {
      await _writeIncompleteTask(task);
    }
    return true;
  }

  Future<void> _writeIncompleteTask(Task task) async {
    final id = task.id;
    await (update(taskTable)..where((t) => t.id.equals(id))).write(
      TaskTableCompanion(
        actualCompletedDate: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );

    if (task.linkedThoughtId != null) {
      await db.thoughtDao.setCompleted(task.linkedThoughtId!, false);
    }
  }

  /// Toggles the [revisitFlag] on a task.
  Future<void> toggleRevisit(int id) async {
    final task = await getTaskById(id);
    if (task == null) return;
    await (update(taskTable)..where((t) => t.id.equals(id))).write(
      TaskTableCompanion(revisitFlag: Value(!task.revisitFlag)),
    );
  }

  /// Updates [lastInteractedAt] for freshness tracking by the Insight Engine.
  Future<void> touchLastInteracted(int id) async {
    await (update(taskTable)..where((t) => t.id.equals(id))).write(
      TaskTableCompanion(lastInteractedAt: Value(DateTime.now())),
    );
  }

  /// Toggles task completion.
  Future<void> toggleTaskCompletion(int id, bool completed) => db.transaction(
    () async {
      final task = await getTaskById(id);
      if (task == null) return;
      final dose = await (db.select(
        db.medicineLogTable,
      )..where((d) => d.linkedTaskId.equals(id))).getSingleOrNull();
      if (dose != null) {
        // Dose correction is the existing explicit exception to sticky generic
        // completion. A timed/lecture task never acquires that exception.
        if (_isTimeBound(task) || task.learningCourseId != null) return;
        final children = await (select(
          taskTable,
        )..where((t) => t.parentTaskId.equals(id))).get();
        if (completed && children.any((t) => t.actualCompletedDate == null)) {
          return;
        }
        await db.medicineDao.syncDoseFromTask(id, completed);
        if (!await syncCompletionFromMedicineDose(id, completed: completed)) {
          throw StateError('Dose completion could not be synchronized');
        }
      } else if (completed) {
        await markComplete(id);
      } else {
        await markIncomplete(id);
      }
    },
  );

  /// Checks if a task is protected by a managed plan or recurring routine.
  Future<PlanChildRestriction?> getTaskProtection(int taskId) async {
    final collectionItem = await (db.select(
      db.planCollectionItemTable,
    )..where((i) => i.taskId.equals(taskId))).getSingleOrNull();
    if (collectionItem != null) {
      final collection =
          await (db.select(db.planCollectionTable)
                ..where((c) => c.id.equals(collectionItem.collectionId)))
              .getSingleOrNull();
      if (collection != null) {
        return PlanChildRestriction(
          planId: collection.id,
          planTitle: collection.title,
          targetType: 'collection_item',
          isRoutine: false,
          allowedActions: const ['open_plan'],
        );
      }
    }
    // 1. Check if linked to PlanOccurrenceTable
    final occ = await db.planDao.getOccurrenceByTaskId(taskId);
    if (occ != null) {
      final plan = await db.planDao.getPlanById(occ.planId);
      if (plan != null && plan.status != 'ended') {
        final isRoutine = plan.recurrenceRule != 'once';
        return PlanChildRestriction(
          planId: plan.id,
          planTitle: plan.title,
          occurrenceId: occ.id,
          targetType: 'task',
          isRoutine: isRoutine,
          allowedActions: isRoutine
              ? const ['skip_session', 'open_routine']
              : const ['skip_plan', 'open_plan'],
          occurrenceDate: occ.eligibleLocalDate,
        );
      }
    }

    // 2. Check if linked to a one-time managed plan via AiCommandTable
    final receipts = await (db.select(
      db.aiCommandTable,
    )..where((r) => r.capability.equals(HomeCaptureService.capability))).get();
    for (final receipt in receipts) {
      try {
        final args = jsonDecode(receipt.argumentsJson) as Map;
        if (args['taskId'] == taskId) {
          final plans = await HomeCaptureService(db).plans();
          if (plans.any((p) => p.task?.id == taskId)) {
            return PlanChildRestriction(
              planId: receipt.requestId,
              planTitle: (args['title'] as String?) ?? 'Managed Plan',
              targetType: 'task',
              isRoutine: false,
              allowedActions: const ['skip_plan', 'open_plan'],
            );
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// The person this to-do calls, or null.
  Future<TaskContact?> contactFor(int taskId) =>
      (db.select(db.taskContactTable)
            ..where((c) => c.taskId.equals(taskId) & c.deletedAt.isNull()))
          .getSingleOrNull();

  Stream<TaskContact?> watchContact(int taskId) =>
      (db.select(db.taskContactTable)
            ..where((c) => c.taskId.equals(taskId) & c.deletedAt.isNull()))
          .watchSingleOrNull();

  /// Saves (or replaces) the person this to-do calls.
  Future<void> setContact(int taskId, String name, String phone) async {
    final now = DateTime.now();
    final old = await (db.select(
      db.taskContactTable,
    )..where((c) => c.taskId.equals(taskId))).getSingleOrNull();
    if (old == null) {
      await db
          .into(db.taskContactTable)
          .insert(
            TaskContactTableCompanion.insert(
              uuid: newUuid(),
              taskId: taskId,
              name: name,
              phone: phone,
              createdAt: now,
              updatedAt: now,
            ),
          );
    } else {
      await (db.update(
        db.taskContactTable,
      )..where((c) => c.id.equals(old.id))).write(
        TaskContactTableCompanion(
          name: Value(name),
          phone: Value(phone),
          updatedAt: Value(now),
          deletedAt: const Value(null),
        ),
      );
    }
  }

  Future<void> clearContact(int taskId) =>
      (db.update(db.taskContactTable)..where((c) => c.taskId.equals(taskId)))
          .write(TaskContactTableCompanion(deletedAt: Value(DateTime.now())));

  /// Deletes the task with [id]. Returns the number of deleted rows (0 or 1).
  /// Plan-owned tasks reject raw deletion and throw [PlanChildProtectionException].
  Future<int> deleteTask(int id, {bool bypassProtection = false}) =>
      db.transaction(() async {
        if (await getTaskById(id) == null) return 0;
        await deleteTaskWithDependents(id, bypassProtection: bypassProtection);
        return 1;
      });

  /// All descendants, linked reminders and sessions are removed atomically.
  /// Reminder deletion records durable native cancellation work in this commit.
  Future<List<int>> deleteTaskWithDependents(
    int id, {
    bool bypassProtection = false,
  }) => db.transaction(() async {
    if (!bypassProtection) {
      final protection = await getTaskProtection(id);
      if (protection != null) {
        throw PlanChildProtectionException(protection);
      }
    }
    final cancelled = <int>[];
    final captured = _DeletedTaskTree([], [], [], []);
    final visiting = <int>{};
    Future<void> remove(int current) async {
      if (!visiting.add(current)) {
        throw StateError(
          'A cyclic task relationship needs repair before deletion',
        );
      }
      final task = await getTaskById(current);
      if (task == null) return;
      final children = await (select(
        taskTable,
      )..where((t) => t.parentTaskId.equals(current))).get();
      for (final child in children) {
        await remove(child.id);
      }
      final reminders = await db.reminderDao.getRemindersByTaskId(current);
      captured.tasks.add(task);
      captured.reminders.addAll(reminders);
      for (final reminder in reminders) {
        captured.links.addAll(
          await (db.select(
            db.thoughtReminderLinkTable,
          )..where((l) => l.reminderId.equals(reminder.id))).get(),
        );
      }
      captured.sessions.addAll(
        await (db.select(
          db.timeSessionTable,
        )..where((s) => s.linkedTaskId.equals(current))).get(),
      );
      cancelled.addAll(reminders.map((r) => r.id));
      await db.reminderDao.deleteRemindersByTaskId(current);
      await (db.update(db.timeSessionTable)
            ..where((s) => s.linkedTaskId.equals(current)))
          .write(const TimeSessionTableCompanion(linkedTaskId: Value(null)));
      await (db.update(db.taskContactTable)
            ..where((c) => c.taskId.equals(current) & c.deletedAt.isNull()))
          .write(TaskContactTableCompanion(deletedAt: Value(DateTime.now())));
      // The buddy stops asking about a to-do that's gone.
      await (db.update(
        db.buddyFollowUpTable,
      )..where((f) => f.taskId.equals(current) & f.deletedAt.isNull())).write(
        BuddyFollowUpTableCompanion(
          deletedAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await (delete(taskTable)..where((t) => t.id.equals(current))).go();
    }

    await remove(id);
    if (captured.tasks.isNotEmpty) {
      _deletedTrees[id] = captured;
      if (_deletedTrees.length > 20) {
        _deletedTrees.remove(_deletedTrees.keys.first);
      }
    }
    return cancelled;
  });
  Future<bool> restoreDeletedTask(int id) => db.transaction(() async {
    if ((await getTaskById(id))?.isArchived == true) {
      return restoreArchivedTask(id);
    }
    final snapshot = _deletedTrees[id];
    if (snapshot == null) return false;
    for (final task in snapshot.tasks) {
      if (await getTaskById(task.id) != null) return false;
    }
    for (final reminder in snapshot.reminders) {
      if (await db.reminderDao.getReminderById(reminder.id) != null) {
        return false;
      }
    }
    final ids = snapshot.tasks.map((t) => t.id).toSet();
    await (db.update(db.taskContactTable)..where((c) => c.taskId.isIn(ids)))
        .write(const TaskContactTableCompanion(deletedAt: Value(null)));
    for (final task in snapshot.tasks.reversed) {
      final sourceExists =
          task.linkedThoughtId == null ||
          await db.thoughtDao.getThoughtById(task.linkedThoughtId!) != null &&
              await getTaskLinkedToThought(task.linkedThoughtId!) == null;
      final parentExists =
          task.parentTaskId == null ||
          ids.contains(task.parentTaskId) ||
          await getTaskById(task.parentTaskId!) != null;
      await into(taskTable).insert(
        task
            .toCompanion(true)
            .copyWith(
              linkedThoughtId: sourceExists
                  ? Value(task.linkedThoughtId)
                  : const Value(null),
              parentTaskId: parentExists
                  ? Value(task.parentTaskId)
                  : const Value(null),
            ),
      );
    }
    for (final reminder in snapshot.reminders) {
      final task = reminder.linkedTaskId == null
          ? null
          : await getTaskById(reminder.linkedTaskId!);
      await db
          .into(db.reminderTable)
          .insert(
            reminder
                .toCompanion(true)
                .copyWith(
                  isActive: Value(
                    reminder.isActive && task?.actualCompletedDate == null,
                  ),
                  alertSyncPending: const Value(true),
                ),
          );
    }
    for (final link in snapshot.links) {
      if (await db.thoughtDao.getThoughtById(link.thoughtId) != null) {
        await db
            .into(db.thoughtReminderLinkTable)
            .insert(link.toCompanion(true));
      }
    }
    for (final session in snapshot.sessions) {
      var restored = session.toCompanion(true);
      if (session.status == 'running') {
        final intervals = jsonDecode(session.pausedIntervals) as List;
        var pausedSeconds = 0;
        for (final interval in intervals) {
          final start = DateTime.tryParse(
            interval['pausedAt']?.toString() ?? '',
          );
          final end = DateTime.tryParse(
            interval['resumedAt']?.toString() ?? '',
          );
          if (start != null && end != null && end.isAfter(start)) {
            pausedSeconds += end.difference(start).inSeconds;
          }
        }
        final boundary = session.startedAt.add(
          Duration(seconds: session.durationSeconds + pausedSeconds),
        );
        intervals.add({
          'pausedAt': boundary.toIso8601String(),
          'resumedAt': null,
        });
        restored = restored.copyWith(
          status: const Value('paused'),
          pausedIntervals: Value(jsonEncode(intervals)),
        );
      }
      final existing = await (db.select(
        db.timeSessionTable,
      )..where((s) => s.id.equals(session.id))).getSingleOrNull();
      if (existing != null && existing.linkedTaskId == null) {
        // Relink it and apply the same pause a fresh restore would get, so
        // an Undo never brings back a timer that kept running meanwhile.
        await (db.update(
          db.timeSessionTable,
        )..where((s) => s.id.equals(session.id))).write(
          TimeSessionTableCompanion(
            linkedTaskId: Value(session.linkedTaskId),
            status: restored.status,
            pausedIntervals: restored.pausedIntervals,
          ),
        );
      } else if (existing == null) {
        await db.into(db.timeSessionTable).insert(restored);
      }
    }
    _deletedTrees.remove(id);
    return true;
  });
}
