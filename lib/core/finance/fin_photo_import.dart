import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:image_picker/image_picker.dart';

import '../database/app_database.dart';
import 'fin_engine.dart';
import 'fin_receipt.dart';
import 'fin_types.dart';

/// Lets the user choose photos. Android's system photo picker: no gallery
/// permission, and only the photos the user picks are ever opened.
abstract class PhotoPicker {
  Future<List<String>> pick();
}

class SystemPhotoPicker implements PhotoPicker {
  @override
  Future<List<String>> pick() async => [
    for (final f in await ImagePicker().pickMultiImage(limit: 20)) f.path,
  ];
}

/// What one import did.
class PhotoImportReport {
  const PhotoImportReport({
    this.photos = 0,
    this.toCheck = 0,
    this.joined = 0,
    this.unreadable = 0,
    this.again = 0,
  });
  final int photos, toCheck, joined, unreadable, again;

  @override
  String toString() =>
      'PhotoImportReport(photos $photos, to check $toCheck, joined $joined, unreadable $unreadable, again $again)';
}

/// Reads receipts, bills and payment screenshots the user picks into the
/// money engine. Text is read on the phone; the photos themselves are not
/// copied or kept. The same photo picked twice is read once.
class FinPhotoImport {
  FinPhotoImport(
    this.db,
    this.engine,
    this.picker,
    this.reader, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final FinEngine engine;
  final PhotoPicker picker;
  final ReceiptReader reader;
  final DateTime Function() _clock;

  /// Opens the picker; null when the user picks nothing.
  Future<PhotoImportReport?> pickAndRead() async {
    final paths = await picker.pick();
    if (paths.isEmpty) return null;
    return readAll(paths);
  }

  Future<PhotoImportReport> readAll(List<String> paths) async {
    var toCheck = 0, joined = 0, unreadable = 0, again = 0;
    try {
      for (final path in paths) {
        final file = File(path);
        final bytes = await file.readAsBytes();
        final id = 'photo:${sha256.convert(bytes)}';
        String text;
        try {
          text = await reader.read(path);
        } catch (_) {
          unreadable++;
          continue;
        }
        if (text.trim().isEmpty) {
          unreadable++;
          continue;
        }
        final taken = await file.lastModified();
        final r = await engine.ingest(
          FinRawInput(
            source: FinSource.receipt,
            sourceRecordId: id,
            sender: 'Photo',
            body: text,
            receivedAt: taken,
          ),
        );
        switch (r.outcome) {
          case FinOutcome.review:
            toCheck++;
          case FinOutcome.linked || FinOutcome.created:
            joined++;
          case FinOutcome.alreadySeen || FinOutcome.duplicateMessage:
            again++;
          case FinOutcome.ignored || FinOutcome.failed:
            unreadable++;
        }
      }
    } finally {
      await reader.close();
    }
    await db
        .into(db.finSourceTable)
        .insertOnConflictUpdate(
          FinSourceTableCompanion.insert(
            source: FinSource.receipt.name,
            enabled: const Value(true),
            lastSyncAt: Value(_clock()),
            lastFound: Value(toCheck + joined),
            updatedAt: _clock(),
          ),
        );
    return PhotoImportReport(
      photos: paths.length,
      toCheck: toCheck,
      joined: joined,
      unreadable: unreadable,
      again: again,
    );
  }

  /// How many photos have been read so far.
  Future<int> count() async {
    final n = db.finRawEventTable.id.count();
    final row =
        await (db.selectOnly(db.finRawEventTable)
              ..addColumns([n])
              ..where(
                db.finRawEventTable.source.equals(FinSource.receipt.name) &
                    db.finRawEventTable.body.equals('').not(),
              ))
            .getSingle();
    return row.read(n) ?? 0;
  }
}
