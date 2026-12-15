import 'package:drift/drift.dart';

/// A book, document or note in the Library (docs/PRODUCT.md §7: uuid key,
/// timestamps and a soft-delete column so sync can follow).
@DataClassName('LibraryItemRow')
class LibraryItemTable extends Table {
  @override
  String get tableName => 'library_items';
  TextColumn get id => text()();
  TextColumn get title => text()();

  /// note, pdf, docx or txt.
  TextColumn get kind => text()();

  /// The shelf it sits on ("Study", "Work"); null means none.
  TextColumn get shelf => text().nullable()();

  /// A private copy of an imported file (never the original).
  TextColumn get filePath => text().nullable()();

  /// A note's text, or the text read out of a Word or text file.
  TextColumn get body => text().nullable()();

  /// Pages in a PDF.
  IntColumn get pageCount => integer().nullable()();

  /// Where you are: a PDF page (0-based) …
  IntColumn get page => integer().nullable()();

  /// … or how far through the text (0–1).
  RealColumn get position => real().withDefault(const Constant(0))();

  /// toRead, reading or done.
  TextColumn get status => text().withDefault(const Constant('toRead'))();
  IntColumn get minutesRead => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastOpenedAt => dateTime().nullable()();
  DateTimeColumn get finishedAt => dateTime().nullable()();

  /// A Things to-do made from it ("Read: …").
  IntColumn get linkedTaskId => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
