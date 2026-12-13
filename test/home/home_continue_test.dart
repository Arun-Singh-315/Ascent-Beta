import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/media/media_history.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/widgets/home_continue_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 13, 21);
  MediaItem play(String title, int minutesAgo, {String artist = ''}) =>
      MediaItem(
        title: title,
        artist: artist,
        package: 'com.spotify.music',
        source: 'Spotify',
        at: now.subtract(Duration(minutes: minutesAgo)),
      );

  Future<void> pump(
    WidgetTester tester,
    List<MediaItem> items, {
    bool dark = false,
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          recentMediaProvider.overrideWith((ref) async => items),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 900),
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(
              body: SingleChildScrollView(child: HomeContinueRow(clock: now)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('nothing played lately: no box at all', (tester) async {
    await pump(tester, const []);
    expect(find.byKey(const ValueKey('home_continue')), findsNothing);
  });

  testWidgets('one play: a labelled box with who, when and Play', (
    tester,
  ) async {
    await pump(tester, [play('Tum Hi Ho', 12, artist: 'Arijit Singh')]);
    expect(find.text('Back to it'), findsOneWidget);
    expect(find.text('Tum Hi Ho'), findsOneWidget);
    expect(find.text('Arijit Singh · Spotify'), findsOneWidget);
    expect(find.text('12 min ago'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_continue_play')), findsOneWidget);
  });

  testWidgets('many plays: the newest big, two earlier lines, no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      [for (var i = 0; i < 120; i++) play('Song number $i', 5 + i)],
      dark: true,
      scale: 2,
    );
    expect(find.text('Song number 0'), findsOneWidget);
    expect(find.textContaining('Song number 2'), findsOneWidget);
    expect(find.textContaining('Song number 3'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
