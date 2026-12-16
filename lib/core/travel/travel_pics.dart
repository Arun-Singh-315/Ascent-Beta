import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Photos of places, kept on the phone once seen so a trip looks the same
/// with no signal. Not personal, so they are left out of backups.
class TravelPics {
  final _going = <String, Future<File?>>{};
  static const _most = 400;
  var _tidied = false;

  Future<File?> get(String url) => _going[url] ??= _get(url).then((f) {
    // Not there this time (no signal): ask again next time.
    if (f == null) unawaited(Future(() => _going.remove(url)));
    return f;
  });

  Future<File?> _get(String url) async {
    try {
      final dir = Directory(
        p.join((await getApplicationSupportDirectory()).path, 'place_photos'),
      );
      final f = File(p.join(dir.path, '${sha1.convert(utf8.encode(url))}'));
      if (await f.exists() && await f.length() > 0) return f;
      await dir.create(recursive: true);
      if (!_tidied) {
        _tidied = true;
        await _tidy(dir);
      }
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8)
        ..userAgent = 'AscentTravel/1.0';
      try {
        final res = await (await client.getUrl(
          Uri.parse(url),
        )).close().timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) return null;
        // Written aside first, so a cut connection never leaves half a photo.
        final part = File('${f.path}.part');
        await res.pipe(part.openWrite()).timeout(const Duration(seconds: 30));
        return await part.rename(f.path);
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return null;
    }
  }

  static Future<void> _tidy(Directory dir) async {
    final files = [
      await for (final f in dir.list())
        if (f is File) (f, (await f.stat()).modified),
    ];
    if (files.length <= _most) return;
    files.sort((a, b) => a.$2.compareTo(b.$2));
    for (final (f, _) in files.take(files.length - _most)) {
      await f.delete();
    }
  }
}

/// Tests give null: no photo, no network.
final travelPicsProvider = Provider<TravelPics?>((ref) => TravelPics());

final placePicProvider = FutureProvider.autoDispose.family<File?, String>(
  (ref, url) async => ref.watch(travelPicsProvider)?.get(url),
);
