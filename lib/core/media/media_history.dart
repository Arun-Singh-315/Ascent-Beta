import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Something played on the phone (a song, a video), from its playback
/// notification. Kept on the phone only (see MediaHistory.kt).
class MediaItem {
  const MediaItem({
    required this.title,
    required this.package,
    required this.source,
    required this.at,
    this.artist = '',
  });
  final String title, artist, package, source;
  final DateTime at;

  static MediaItem? fromMap(Map m) {
    final title = '${m['title'] ?? ''}'.trim();
    final package = '${m['package'] ?? ''}'.trim();
    if (title.isEmpty || package.isEmpty) return null;
    return MediaItem(
      title: title,
      artist: '${m['artist'] ?? ''}'.trim(),
      package: package,
      source: '${m['source'] ?? ''}'.trim(),
      at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0),
    );
  }
}

/// The one to offer "Continue" for: the newest, played within [within].
MediaItem? continueItem(
  List<MediaItem> items,
  DateTime now, {
  Duration within = const Duration(hours: 12),
}) {
  final recent = continueItems(items, now, within: within, max: 1);
  return recent.isEmpty ? null : recent.first;
}

/// What Home's "Back to it" card shows: the newest few played within
/// [within], each title once (a song played twice shows once).
List<MediaItem> continueItems(
  List<MediaItem> items,
  DateTime now, {
  Duration within = const Duration(hours: 12),
  int max = 3,
}) {
  final out = <MediaItem>[];
  final seen = <String>{};
  for (final i in items) {
    if (out.length >= max) break;
    if (now.difference(i.at) > within) continue;
    if (seen.add('${i.package}|${i.title.toLowerCase()}')) out.add(i);
  }
  return out;
}

/// "Just now", "12 min ago", "2 h ago".
String playedAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  return '${d.inHours} h ago';
}

/// Reads and forgets the phone's media history; resumes playback.
class MediaHistory {
  const MediaHistory();
  static const _channel = MethodChannel('ascent/music');

  Future<List<MediaItem>> recent() async {
    try {
      final raw = await _channel.invokeListMethod<Map>('history') ?? const [];
      return [for (final m in raw) ?MediaItem.fromMap(m)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> forget() async {
    try {
      await _channel.invokeMethod<void>('forget');
    } catch (_) {}
  }

  /// Asks [package]'s player to play; false when it can't be reached.
  Future<bool> resume(String package) async {
    try {
      return await _channel.invokeMethod<bool>('control', {
            'package': package,
            'action': 'resume',
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

final mediaHistoryProvider = Provider((ref) => const MediaHistory());

/// What was played lately, newest first.
final recentMediaProvider = FutureProvider.autoDispose<List<MediaItem>>(
  (ref) => ref.watch(mediaHistoryProvider).recent(),
);
