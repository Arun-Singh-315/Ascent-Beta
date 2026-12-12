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
}
