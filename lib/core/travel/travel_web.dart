import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Wikipedia, Wikidata and Wikivoyage together answer ten questions a minute
/// from one phone. This keeps count, so a plan waits its turn instead of
/// being refused, and typing never uses up what the plan needs.
class WikiBudget {
  WikiBudget({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  final _asked = <DateTime>[];
  DateTime? _closedUntil;

  static const perMinute = 9;

  void _tidy() {
    final from = _clock().subtract(const Duration(seconds: 61));
    _asked.removeWhere((t) => t.isBefore(from));
  }

  /// Whether a small question may use one now, leaving [keep] free.
  bool spare({int keep = 6}) {
    _tidy();
    return wait == Duration.zero && _asked.length < perMinute - keep;
  }

  /// How long until the next question may go.
  Duration get wait {
    _tidy();
    final now = _clock();
    var w = Duration.zero;
    if (_asked.length >= perMinute) {
      w = _asked[_asked.length - perMinute]
          .add(const Duration(seconds: 61))
          .difference(now);
    }
    if (_closedUntil case final c? when c.difference(now) > w) {
      w = c.difference(now);
    }
    return w.isNegative ? Duration.zero : w;
  }

  void used() => _asked.add(_clock());
  void refused(int seconds) =>
      _closedUntil = _clock().add(Duration(seconds: seconds.clamp(1, 70)));
}

final wikiBudget = WikiBudget();

bool _wiki(Uri u) =>
    u.host.endsWith('wikipedia.org') ||
    u.host.endsWith('wikidata.org') ||
    u.host.endsWith('wikivoyage.org');

/// One JSON answer from an open map or encyclopedia. Nothing about the
/// person is sent: no name, no account, only what is being looked up.
/// [patience] is how long it may wait for its turn.
Future<dynamic> travelJson(
  Uri uri,
  Duration limit, {
  Duration patience = const Duration(seconds: 10),
}) async {
  final give = DateTime.now().add(patience);
  for (var go = 0; ; go++) {
    if (_wiki(uri)) {
      for (var w = wikiBudget.wait; w > Duration.zero; w = wikiBudget.wait) {
        if (DateTime.now().add(w).isAfter(give)) {
          throw HttpException('busy', uri: uri);
        }
        await Future<void>.delayed(w + const Duration(milliseconds: 50));
      }
      wikiBudget.used();
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'AscentTravel/1.0';
    try {
      final res = await (await client.getUrl(uri)).close().timeout(limit);
      if (res.statusCode == 200) {
        return jsonDecode(
          await res.transform(utf8.decoder).join().timeout(limit),
        );
      }
      if (res.statusCode != 429) {
        throw HttpException('${res.statusCode}', uri: uri);
      }
      final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? 5;
      debugPrint('${uri.host} is busy for $wait s');
      if (_wiki(uri)) wikiBudget.refused(wait);
      if (go >= 2 ||
          DateTime.now().add(Duration(seconds: wait)).isAfter(give)) {
        throw HttpException('429', uri: uri);
      }
      if (!_wiki(uri)) await Future<void>.delayed(Duration(seconds: wait));
    } finally {
      client.close(force: true);
    }
  }
}
