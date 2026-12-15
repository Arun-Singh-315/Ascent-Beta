import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../database/app_database.dart';
import '../utils/uuid.dart';

/// What a Library item is.
enum LibraryKind {
  note('Note'),
  pdf('PDF'),
  docx('Word'),
  txt('Text');

  const LibraryKind(this.label);
  final String label;

  static LibraryKind from(String v) =>
      LibraryKind.values.where((k) => k.name == v).firstOrNull ??
      LibraryKind.txt;

  /// The kind for a file name, or null when Ascent can't open it.
  static LibraryKind? forFile(String name) =>
      switch (p.extension(name).toLowerCase()) {
        '.pdf' => LibraryKind.pdf,
        '.docx' => LibraryKind.docx,
        '.txt' || '.md' || '.markdown' => LibraryKind.txt,
        _ => null,
      };
}

/// Reading status, as the tracker shows it.
enum LibraryStatus {
  toRead('To read'),
  reading('Reading'),
  done('Finished');

  const LibraryStatus(this.label);
  final String label;

  static LibraryStatus from(String v) =>
      LibraryStatus.values.where((s) => s.name == v).firstOrNull ??
      LibraryStatus.toRead;
}

/// How far through an item is, 0–1, whatever its kind.
double libraryProgress(LibraryItemRow i) {
  if (i.status == LibraryStatus.done.name) return 1;
  if (i.kind == LibraryKind.pdf.name) {
    final n = i.pageCount ?? 0;
    if (n <= 1) return 0;
    return ((i.page ?? 0) / (n - 1)).clamp(0.0, 1.0);
  }
  return i.position.clamp(0.0, 1.0);
}

/// The text of a .docx file: one paragraph per line, headings as "# ".
/// Pure (bytes in, text out) so it runs offline and is easy to test.
String docxToText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final doc = zip.findFile('word/document.xml');
  if (doc == null) throw const FormatException('Not a Word document.');
  final xml = XmlDocument.parse(utf8.decode(doc.content, allowMalformed: true));
  final out = <String>[];
  for (final para in xml.findAllElements('w:p')) {
    final style = para
        .findAllElements('w:pStyle')
        .firstOrNull
        ?.getAttribute('w:val');
    final list = para.findAllElements('w:numPr').isNotEmpty;
    final text = para
        .findAllElements('w:t')
        .map((t) => t.innerText)
        .join()
        .trim();
    if (text.isEmpty) {
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      continue;
    }
    final heading =
        style != null &&
        (style.toLowerCase().startsWith('heading') || style == 'Title');
    out.add(
      heading
          ? '# $text'
          : list
          ? '• $text'
          : text,
    );
  }
  return out.join('\n').trim();
}

/// The one write path for the Library (docs/PRODUCT.md §7).
class LibraryService {
  LibraryService(this.db, {DateTime Function()? clock, this.folder})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;

  /// Where imported files are copied (the app's private documents folder).
  final Future<Directory> Function()? folder;

  Stream<List<LibraryItemRow>> watchAll() =>
      (db.select(db.libraryItemTable)
            ..where((i) => i.deletedAt.isNull())
            ..orderBy([
              (i) => OrderingTerm.desc(i.lastOpenedAt),
              (i) => OrderingTerm.desc(i.createdAt),
            ]))
          .watch();

  Stream<LibraryItemRow?> watch(String id) => (db.select(
    db.libraryItemTable,
  )..where((i) => i.id.equals(id))).watchSingleOrNull();

  Future<LibraryItemRow?> get(String id) => (db.select(
    db.libraryItemTable,
  )..where((i) => i.id.equals(id))).getSingleOrNull();

  /// Writes a note. Only the title or the text is needed.
  Future<String> addNote({
    required String title,
    required String body,
    String? shelf,
  }) async {
    final t = title.trim().isNotEmpty
        ? title.trim()
        : body.trim().split('\n').first.replaceFirst(RegExp(r'^#\s*'), '');
    if (t.isEmpty) throw ArgumentError('Write something first.');
    return _insert(
      title: t.length > 120 ? '${t.substring(0, 117)}…' : t,
      kind: LibraryKind.note,
      body: body.trim(),
      shelf: shelf,
    );
  }

  Future<void> editNote(String id, {String? title, String? body}) =>
      (db.update(db.libraryItemTable)..where((i) => i.id.equals(id))).write(
        LibraryItemTableCompanion(
          title: title == null || title.trim().isEmpty
              ? const Value.absent()
              : Value(title.trim()),
          body: body == null ? const Value.absent() : Value(body.trim()),
          updatedAt: Value(clock()),
        ),
      );

  /// Imports a file Ascent can read: a private copy is kept, and Word or
  /// text files are read into text for the reader.
  Future<String> importFile(String path, {String? name, String? shelf}) async {
    final fileName = name ?? p.basename(path);
    final kind = LibraryKind.forFile(fileName);
    if (kind == null) {
      throw ArgumentError('Ascent can open PDF, Word (.docx) and text files.');
    }
    final source = File(path);
    final bytes = await source.readAsBytes();
    String? body;
    if (kind == LibraryKind.docx) {
      body = docxToText(bytes);
    } else if (kind == LibraryKind.txt) {
      body = utf8.decode(bytes, allowMalformed: true);
    }
    String? copy;
    if (folder != null) {
      final dir = Directory(p.join((await folder!()).path, 'library'));
      await dir.create(recursive: true);
      copy = p.join(dir.path, '${newUuid()}${p.extension(fileName)}');
      await File(copy).writeAsBytes(bytes);
    } else {
      copy = path;
    }
    final title = p
        .basenameWithoutExtension(fileName)
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    return _insert(
      title: title.isEmpty ? kind.label : title,
      kind: kind,
      filePath: copy,
      body: body,
      shelf: shelf,
    );
  }

  Future<String> _insert({
    required String title,
    required LibraryKind kind,
    String? filePath,
    String? body,
    String? shelf,
  }) async {
    final now = clock();
    final id = newUuid();
    await db
        .into(db.libraryItemTable)
        .insert(
          LibraryItemTableCompanion.insert(
            id: id,
            title: title,
            kind: kind.name,
            shelf: Value(shelf?.trim().isEmpty ?? true ? null : shelf!.trim()),
            filePath: Value(filePath),
            body: Value(body),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  /// Opening an item marks it as reading and remembers when.
  Future<void> opened(String id) async {
    final i = await get(id);
    if (i == null) return;
    await (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
      LibraryItemTableCompanion(
        lastOpenedAt: Value(clock()),
        status: i.status == LibraryStatus.toRead.name
            ? Value(LibraryStatus.reading.name)
            : const Value.absent(),
        updatedAt: Value(clock()),
      ),
    );
  }

  /// Saves where you are: a PDF page (with the page count) or a position
  /// through the text (0–1).
  Future<void> saveProgress(
    String id, {
    int? page,
    int? pageCount,
    double? position,
  }) => (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
    LibraryItemTableCompanion(
      page: page == null ? const Value.absent() : Value(page),
      pageCount: pageCount == null ? const Value.absent() : Value(pageCount),
      position: position == null
          ? const Value.absent()
          : Value(position.clamp(0.0, 1.0)),
      updatedAt: Value(clock()),
    ),
  );

  /// Adds reading time (the reader calls this when it closes).
  Future<void> addMinutes(String id, int minutes) async {
    if (minutes <= 0) return;
    await db.customStatement(
      'UPDATE library_items SET minutes_read = minutes_read + ?, '
      'updated_at = ? WHERE id = ?',
      [minutes, clock().millisecondsSinceEpoch ~/ 1000, id],
    );
  }

  Future<void> setStatus(String id, LibraryStatus status) =>
      (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
        LibraryItemTableCompanion(
          status: Value(status.name),
          finishedAt: Value(status == LibraryStatus.done ? clock() : null),
          updatedAt: Value(clock()),
        ),
      );

  Future<void> rename(String id, String title) {
    final t = title.trim();
    if (t.isEmpty) throw ArgumentError('Give it a name.');
    return (db.update(
      db.libraryItemTable,
    )..where((r) => r.id.equals(id))).write(
      LibraryItemTableCompanion(title: Value(t), updatedAt: Value(clock())),
    );
  }

  Future<void> moveToShelf(String id, String? shelf) =>
      (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
        LibraryItemTableCompanion(
          shelf: Value(shelf?.trim().isEmpty ?? true ? null : shelf!.trim()),
          updatedAt: Value(clock()),
        ),
      );

  /// Soft delete (Undo restores). The private file stays until then.
  Future<DateTime> delete(String id) async {
    final now = clock();
    await (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
      LibraryItemTableCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    return now;
  }

  Future<void> restore(String id) =>
      (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
        LibraryItemTableCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(clock()),
        ),
      );

  /// Adds "Read: title" to Things for today and links it here.
  Future<int> addToThings(String id) async {
    final i = await get(id);
    if (i == null) throw ArgumentError('This item no longer exists.');
    final now = clock();
    final verb = i.kind == LibraryKind.note.name ? 'Review' : 'Read';
    final taskId = await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: '$verb: ${i.title}',
        plannedDate: Value(DateTime(now.year, now.month, now.day)),
        estimatedMinutes: const Value(25),
      ),
    );
    await (db.update(db.libraryItemTable)..where((r) => r.id.equals(id))).write(
      LibraryItemTableCompanion(
        linkedTaskId: Value(taskId),
        updatedAt: Value(now),
      ),
    );
    return taskId;
  }
}
