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
  for (final i in items) {
    if (now.difference(i.at) <= within) return i;
  }
  return null;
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
