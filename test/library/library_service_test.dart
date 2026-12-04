import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/library/library_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _docx(String bodyXml) {
  final xml =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>$bodyXml</w:body></w:document>';
  final a = Archive()
    ..addFile(ArchiveFile.bytes('word/document.xml', utf8.encode(xml)));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  late AppDatabase db;
  late LibraryService lib;
  late Directory tmp;
  final now = DateTime(2026, 11, 30, 9);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tmp = await Directory.systemTemp.createTemp('library_test');
    lib = LibraryService(db, clock: () => now, folder: () async => tmp);
  });
  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  test('Word files become readable text with headings and bullets', () {
    final text = docxToText(
      _docx(
        '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>'
        '<w:r><w:t>Chapter 1</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>Hello </w:t></w:r><w:r><w:t>₹ world</w:t></w:r></w:p>'
        '<w:p><w:pPr><w:numPr/></w:pPr><w:r><w:t>First point</w:t></w:r></w:p>',
      ),
    );
    expect(text, '# Chapter 1\nHello ₹ world\n• First point');
  });

  test('importing keeps a private copy and reads the text', () async {
    final f = File('${tmp.path}/my_study-notes.docx')
      ..writeAsBytesSync(_docx('<w:p><w:r><w:t>Body</w:t></w:r></w:p>'));
    final id = await lib.importFile(f.path, shelf: 'Study');
    final i = (await lib.get(id))!;
    expect(i.title, 'my study notes');
    expect(i.kind, 'docx');
    expect(i.body, 'Body');
    expect(i.shelf, 'Study');
    expect(i.filePath, isNot(f.path));
    expect(File(i.filePath!).existsSync(), isTrue);
    expect(() => lib.importFile('${tmp.path}/x.zip'), throwsArgumentError);
  });

  test('progress, status and time make the tracker', () async {
    final id = await lib.addNote(title: '', body: '# Kafka notes\nStreams');
    expect((await lib.get(id))!.title, 'Kafka notes');
    await lib.opened(id);
    await lib.saveProgress(id, position: .42);
    await lib.addMinutes(id, 12);
    var i = (await lib.get(id))!;
    expect(i.status, 'reading');
    expect(libraryProgress(i), .42);
    expect(i.minutesRead, 12);
    await lib.setStatus(id, LibraryStatus.done);
    i = (await lib.get(id))!;
    expect(libraryProgress(i), 1);
    expect(i.finishedAt, now);
  });

  test('a PDF tracks pages; Add to Things makes a linked to-do', () async {
    final f = File('${tmp.path}/Atomic Habits.pdf')..writeAsBytesSync([1, 2]);
    final id = await lib.importFile(f.path);
    await lib.saveProgress(id, page: 49, pageCount: 101);
    expect(libraryProgress((await lib.get(id))!), .49);
    final task = await lib.addToThings(id);
    final t = await db.taskDao.getTaskById(task);
    expect(t!.title, 'Read: Atomic Habits');
    expect((await lib.get(id))!.linkedTaskId, task);
  });

  test('delete is soft and Undo brings it back', () async {
    final id = await lib.addNote(title: 'Ideas', body: 'x');
    await lib.delete(id);
    expect(await lib.watchAll().first, isEmpty);
    await lib.restore(id);
    expect((await lib.watchAll().first).single.id, id);
  });
}
