import 'package:ascent/core/media/media_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 12, 21);
  MediaItem item(String t, DateTime at) => MediaItem(
    title: t,
    package: 'com.spotify.music',
    source: 'Spotify',
    at: at,
  );

  test('Continue offers the newest played within 12 hours', () {
    final items = [
      item('Tum Hi Ho', DateTime(2026, 12, 12, 19)),
      item('Kesariya', DateTime(2026, 12, 12, 8)),
    ];
    expect(continueItem(items, now)?.title, 'Tum Hi Ho');
    expect(continueItem([item('Old', DateTime(2026, 12, 11, 6))], now), isNull);
    expect(continueItem(const [], now), isNull);
  });

  test('history rows read safely', () {
    expect(
      MediaItem.fromMap({
        'title': 'Lo-fi beats',
        'artist': 'ChilledCow',
        'package': 'com.google.android.youtube',
        'source': 'YouTube',
        'at': now.millisecondsSinceEpoch,
      })?.source,
      'YouTube',
    );
    expect(MediaItem.fromMap({'title': '', 'package': 'x'}), isNull);
  });

  test('Back to it lists the newest few, each title once', () {
    final items = [
      item('Tum Hi Ho', DateTime(2026, 12, 12, 20, 48)),
      item('tum hi ho', DateTime(2026, 12, 12, 19)),
      item('Kesariya', DateTime(2026, 12, 12, 18)),
      item('Raabta', DateTime(2026, 12, 12, 17)),
      item('Apna Bana Le', DateTime(2026, 12, 12, 16)),
      item('Old', DateTime(2026, 12, 11, 6)),
    ];
    expect(continueItems(items, now).map((i) => i.title), [
      'Tum Hi Ho',
      'Kesariya',
      'Raabta',
    ]);
    expect(playedAgo(DateTime(2026, 12, 12, 20, 48), now), '12 min ago');
    expect(playedAgo(DateTime(2026, 12, 12, 19), now), '2 h ago');
    expect(playedAgo(now, now), 'Just now');
  });
}
