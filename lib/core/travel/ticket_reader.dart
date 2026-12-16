import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import 'booking_service.dart';

/// The PDF needs a password before it can be read. [canAsk] is false on
/// phones whose Android can't open locked PDFs at all.
class TicketLocked implements Exception {
  const TicketLocked({this.canAsk = true, this.wrong = false});
  final bool canAsk, wrong;
}

/// Too big or not a photo or PDF.
class TicketUnreadable implements Exception {
  const TicketUnreadable(this.reason);
  final String reason;
}

/// Gets tickets from the phone and reads their words, all on the phone.
/// Swapped for a fake in tests.
abstract class TicketSource {
  /// Photos or PDFs the person picks; empty when they back out.
  Future<List<String>> pick();
  Future<String?> camera();
  Future<String?> clipboard();
  Future<TicketFile> load(String path);
  Future<String> read(String path, {String? password});
}

const _maxBytes = 10 * 1024 * 1024;

class DeviceTicketSource implements TicketSource {
  static const _pdf = MethodChannel('ascent/pdf');

  @override
  Future<List<String>> pick() async {
    final r = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic'],
    );
    return [for (final f in r) ?f.path];
  }

  @override
  Future<String?> camera() async => (await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: 2400,
    maxHeight: 2400,
    imageQuality: 88,
  ))?.path;

  @override
  Future<String?> clipboard() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;

  @override
  Future<TicketFile> load(String path) async {
    final f = File(path);
    final size = await f.length();
    if (size > _maxBytes) {
      throw const TicketUnreadable('This file is over 10 MB.');
    }
    return TicketFile(p.basename(path), await f.readAsBytes());
  }

  @override
  Future<String> read(String path, {String? password}) async {
    if (!_isPdf(path)) return _photo(path);
    final List<String> pages;
    try {
      pages =
          await _pdf.invokeListMethod<String>('pages', {
            'path': path,
            'password': password,
          }) ??
          const [];
    } on PlatformException catch (e) {
      if (e.code == 'locked') {
        throw TicketLocked(canAsk: e.details == true, wrong: password != null);
      }
      throw const TicketUnreadable('This PDF could not be opened.');
    }
    try {
      return [for (final x in pages) await _photo(x)].join('\n');
    } finally {
      for (final x in pages) {
        File(x).delete().ignore();
      }
    }
  }

  static bool _isPdf(String path) {
    if (p.extension(path).toLowerCase() == '.pdf') return true;
    final f = File(path).openSync();
    try {
      return String.fromCharCodes(f.readSync(4)) == '%PDF';
    } finally {
      f.closeSync();
    }
  }

  Future<String> _photo(String path) async {
    final r = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final t = await r.processImage(InputImage.fromFilePath(path));
      return ticketRows([
        for (final b in t.blocks)
          for (final l in b.lines) (l.text, l.boundingBox),
      ]);
    } finally {
      await r.close();
    }
  }
}

/// Puts words back on their printed lines. A reader returns a table column
/// by column; a ticket only makes sense row by row ("1 Arun 28 M S4 33").
String ticketRows(List<(String, Rect)> parts) {
  final left = [...parts]
    ..sort((a, b) => a.$2.center.dy.compareTo(b.$2.center.dy));
  final rows = <List<(String, Rect)>>[];
  for (final x in left) {
    final row = rows.lastOrNull;
    if (row != null) {
      final y =
          row.map((r) => r.$2.center.dy).reduce((a, b) => a + b) / row.length;
      final h = [
        x.$2.height,
        ...row.map((r) => r.$2.height),
      ].reduce((a, b) => a < b ? a : b);
      if ((x.$2.center.dy - y).abs() < h * .5) {
        row.add(x);
        continue;
      }
    }
    rows.add([x]);
  }
  return [
    for (final r in rows)
      (r..sort((a, b) => a.$2.left.compareTo(b.$2.left)))
          .map((x) => x.$1)
          .join('  '),
  ].join('\n');
}

final ticketSourceProvider = Provider<TicketSource>(
  (ref) => DeviceTicketSource(),
);
