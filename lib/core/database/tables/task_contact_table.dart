import 'package:drift/drift.dart';

/// The person a to-do is about ("Call mom" → Mom, +91 98…), so the to-do
/// and its reminder can call them in one tap. One per to-do.
@DataClassName('TaskContact')
class TaskContactTable extends Table {
  @override
  String get tableName => 'task_contacts';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get taskId => integer().unique()();
  TextColumn get name => text()();
  TextColumn get phone => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// Set when the to-do is deleted (so Undo can bring it back).
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
