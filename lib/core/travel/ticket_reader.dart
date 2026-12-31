import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

const _maxBytes = 12 * 1024 * 1024;

class DeviceTicketSource implements TicketSource {
  static const _pdf = MethodChannel('ascent/pdf');

  @override
  Future<List<String>> pick() async {
    final r = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic'],
    );
    final out = <String>[];
    for (final f in r) {
      // file_picker v12 returns path == null for ALL Android content:// URIs
      // (Downloads, WhatsApp, Gmail, Google Drive)! Always materialize them
      // into a real seekable local temp file preserving the true filename.
      final localPath = f.path;
      if (localPath != null && localPath.isNotEmpty) {
        out.add(localPath);
        continue;
      }
      final uriStr = f.uri.toString();
      if (uriStr.startsWith('content://')) {
        try {
          final bytes = await f.readAsBytes();
          if (bytes.isEmpty) {
            throw const TicketUnreadable('This file is empty (0 bytes).');
          }
          if (bytes.length > _maxBytes) {
            final mb = (bytes.length / (1024 * 1024)).toStringAsFixed(1);
            throw TicketUnreadable(
              'This file is $mb MB (limit 12 MB). Compress it or share a screenshot.',
            );
          }
          final dir = await getTemporaryDirectory();
          final safeName = f.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
          final ext = p.extension(safeName).isNotEmpty
              ? ''
              : (bytes.length >= 4 &&
                        String.fromCharCodes(bytes.take(4)) == '%PDF'
                    ? '.pdf'
                    : '.bin');
          final tmp = File(
            p.join(
              dir.path,
              'ticket_${DateTime.now().microsecondsSinceEpoch}_$safeName$ext',
            ),
          );
          await tmp.writeAsBytes(bytes, flush: true);
          out.add(tmp.path);
          continue;
        } on TicketUnreadable {
          rethrow;
        } catch (_) {
          // Fallback to native Android copyUri channel in load()/read().
          out.add(uriStr);
          continue;
        }
      }
      if (uriStr.isNotEmpty) {
        out.add(uriStr);
      }
    }
    return out;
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

  Future<String> _materializeIfUri(String path) async {
    if (!path.startsWith('content://')) return path;
    try {
      final local = await _pdf.invokeMethod<String>('copyUri', {'uri': path});
      if (local != null && local.isNotEmpty) return local;
    } on PlatformException catch (e) {
      throw TicketUnreadable(e.message ?? 'Could not read that file.');
    }
    throw const TicketUnreadable('Could not read that file.');
  }

  @override
  Future<TicketFile> load(String path) async {
    final resolved = await _materializeIfUri(path);
    final isTemp = resolved != path;
    final f = File(resolved);
    try {
      if (!await f.exists()) {
        throw const TicketUnreadable('This file could not be found.');
      }
      final size = await f.length();
      if (size == 0) {
        throw const TicketUnreadable('This file is empty (0 bytes).');
      }
      if (size > _maxBytes) {
        final mb = (size / (1024 * 1024)).toStringAsFixed(1);
        throw TicketUnreadable(
          'This file is $mb MB (limit 12 MB). Compress it or share a screenshot.',
        );
      }
      final bytes = await f.readAsBytes();
      if (p.extension(resolved).toLowerCase() == '.pdf' &&
          !_hasPdfHeader(bytes)) {
        throw const TicketUnreadable('This PDF appears damaged or unreadable.');
      }
      var name = isTemp
          ? path.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => p.basename(resolved))
          : p.basename(path);
      if (name.isEmpty) name = p.basename(resolved);
      if (isTemp && p.extension(resolved).toLowerCase() == '.pdf' && !name.toLowerCase().endsWith('.pdf')) {
        name = '$name.pdf';
      }
      return TicketFile(name, bytes);
    } finally {
      if (isTemp) f.delete().ignore();
    }
  }

  @override
  Future<String> read(String path, {String? password}) async {
    final resolved = await _materializeIfUri(path);
    final isTemp = resolved != path;
    try {
      if (!_isPdf(resolved)) return await _photo(resolved);
      // 1. Try exact native vector PDF text extraction FIRST (instant, zero OCR
      //    errors on IRCTC, MakeMyTrip, IndiGo, RedBus, Booking.com e-tickets).
      try {
        final directText = await _pdf.invokeMethod<String>('text', {
          'path': resolved,
          'password': password,
        });
        if (directText != null &&
            directText.replaceAll(RegExp(r'\s+'), '').length >= 40) {
          return directText;
        }
      } on PlatformException catch (e) {
        if (e.code == 'locked') {
          throw TicketLocked(canAsk: e.details == true, wrong: password != null);
        }
        // Any non-locked extraction error falls through cleanly to OCR below.
      }
      // 2. Fallback for scanned/image-only PDFs: render pages & run ML Kit OCR.
      final List<String> pages;
      try {
        pages =
            await _pdf.invokeListMethod<String>('pages', {
              'path': resolved,
              'password': password,
            }) ??
            const [];
      } on PlatformException catch (e) {
        if (e.code == 'locked') {
          throw TicketLocked(canAsk: e.details == true, wrong: password != null);
        }
        final detail = e.message?.trim();
        throw TicketUnreadable(
          detail != null && detail.isNotEmpty
              ? 'Could not open PDF ($detail).'
              : 'This PDF could not be opened.',
        );
      }
      try {
        return [for (final x in pages) await _photo(x)].join('\n');
      } finally {
        for (final x in pages) {
          File(x).delete().ignore();
        }
      }
    } finally {
      if (isTemp) File(resolved).delete().ignore();
    }
  }

  static bool _hasPdfHeader(List<int> bytes) {
    final limit = math.min(bytes.length, 1024);
    for (var i = 0; i + 4 <= limit; i++) {
      if (bytes[i] == 0x25 && // %
          bytes[i + 1] == 0x50 && // P
          bytes[i + 2] == 0x44 && // D
          bytes[i + 3] == 0x46) { // F
        return true;
      }
    }
    return false;
  }

  static bool _isPdf(String path) {
    if (p.extension(path).toLowerCase() == '.pdf') return true;
    try {
      final f = File(path);
      if (!f.existsSync() || f.lengthSync() < 4) return false;
      final raf = f.openSync();
      try {
        return _hasPdfHeader(raf.readSync(1024));
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return false;
    }
  }

  Future<String> _photo(String path) async {
    final r = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final t = await r.processImage(InputImage.fromFilePath(path));
      final lines = [for (final b in t.blocks) ...b.lines];
      final tilts = [for (final l in lines) ?l.angle]..sort();
      return ticketRows([
        for (final l in lines)
          (
            spacedWords([for (final e in l.elements) (e.text, e.boundingBox)]),
            l.boundingBox,
          ),
      ], tilt: tilts.isEmpty ? 0 : tilts[tilts.length ~/ 2]);
    } finally {
      await r.close();
    }
  }
}

/// One printed line. A wide gap stays wide (two spaces): the reader drops
/// signs it doesn't know, so "Delhi → Goa" arrives as two words far apart.
String spacedWords(List<(String, Rect)> words) {
  final out = StringBuffer();
  for (final (i, w) in words.indexed) {
    if (i > 0) {
      final gap = w.$2.left - words[i - 1].$2.right;
      out.write(gap > w.$2.height * .9 ? '  ' : ' ');
    }
    out.write(w.$1);
  }
  return out.toString();
}

/// Puts words back on their printed lines. A reader returns a table column
/// by column; a ticket only makes sense row by row ("1 Arun 28 M S4 33").
/// [tilt] is how far the photo leans, in degrees; it is straightened first,
/// or each row would run into the next.
String ticketRows(List<(String, Rect)> tilted, {double tilt = 0}) {
  final a = -tilt * math.pi / 180;
  final parts = [
    for (final (text, box) in tilted)
      (
        text,
        Rect.fromCenter(
          center: Offset(
            box.center.dx * math.cos(a) - box.center.dy * math.sin(a),
            box.center.dx * math.sin(a) + box.center.dy * math.cos(a),
          ),
          width: box.width,
          // A leaning line's box is taller than its letters.
          height: math.max(
            box.height - box.width * math.sin(a).abs(),
            box.height * .3,
          ),
        ),
      ),
  ];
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
