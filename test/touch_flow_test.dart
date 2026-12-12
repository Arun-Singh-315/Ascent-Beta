import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/model/home_day_provider.dart';
import 'package:ascent/features/home/v7/home_airy.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_dismissible.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';
import 'package:ascent/shared/widgets/swipe_hint.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records haptics sent to the platform.
List<String> _recordHaptics() {
  final calls = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add('${call.arguments}'.split('.').last);
        }
        return null;
      });
  return calls;
}

Widget _app(Widget home, {bool dark = false, double scale = 1}) => MaterialApp(
  theme: dark ? AscentTheme.dark() : AscentTheme.light(),
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: c!,
  ),
  home: Scaffold(body: home),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Swipe rows', () {
    testWidgets('one tick past the commit point, a softer one back', (t) async {
      final haptics = _recordHaptics();
      await t.pumpWidget(
        _app(
          AscentDismissible(
            key: const ValueKey('row'),
            dismissThresholds: const {DismissDirection.startToEnd: .35},
            confirmDismiss: (_) async => false,
            background: SwipeHint(
              leading: true,
              color: Colors.green,
              icon: AppIcons.checkCircle,
              label: 'Complete',
            ),
            secondaryBackground: SwipeHint(
              leading: false,
              color: Colors.blue,
              icon: AppIcons.moreHoriz,
              label: 'More',
            ),
            child: const SizedBox(
              height: 60,
              width: double.infinity,
              child: Text('Call mom'),
            ),
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.text('Call mom')));
      await g.moveBy(const Offset(40, 0));
      await t.pump();
      expect(haptics, isEmpty);
      await g.moveBy(const Offset(300, 0));
      await t.pump();
      expect(haptics, ['mediumImpact']);
      // The hint pops at the commit point.
      final scale = t.widget<AnimatedScale>(find.byType(AnimatedScale).first);
      expect(scale.scale, greaterThan(1));
      await g.moveBy(const Offset(-320, 0));
      await t.pump();
      expect(haptics, ['mediumImpact', 'selectionClick']);
      await g.up();
      await t.pumpAndSettle();
    });
  });

  group('Panels grow out of the card', () {
    testWidgets('with an origin the panel scales from that spot', (t) async {
      await t.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showAscentSheet<void>(
                context: context,
                origin: const Rect.fromLTWH(0, 0, 100, 40),
                builder: (_) => const Text('Panel'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pump(const Duration(milliseconds: 50));
      final scale = t.widget<ScaleTransition>(
        find
            .ancestor(
              of: find.text('Panel'),
              matching: find.byType(ScaleTransition),
            )
            .first,
      );
      expect(scale.alignment, isNot(Alignment.center));
      expect(scale.alignment.x, lessThan(0));
      await t.pumpAndSettle();
      expect(find.text('Panel'), findsOne);
    });
  });

  group('Water scrub', () {
    test('a glass for every quarter of the card, up to 2 litres', () {
      expect(waterScrubMl(-50, 100), 0);
      expect(waterScrubMl(24, 100), 0);
      expect(waterScrubMl(25, 100), 250);
      expect(waterScrubMl(60, 100), 500);
      expect(waterScrubMl(900, 100), 2000);
    });

    for (final dark in [false, true]) {
      testWidgets('slide logs once, with Undo, dark=$dark', (t) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        const lines = [
          SummaryLine(label: 'Things', value: '1', unit: '', progress: .5),
          SummaryLine(label: 'Water', value: '–', unit: '', progress: 0),
          SummaryLine(label: 'Focus', value: '–', unit: '', progress: 0),
        ];
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              sharedPreferencesProvider.overrideWithValue(prefs),
              homeSummaryProvider.overrideWithValue(
                const DaySummary(percent: 50, lines: lines),
              ),
              todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(0)),
              dailyWaterGoalStreamProvider.overrideWith(
                (ref) => Stream.value(2000),
              ),
              currentMonthSpendingStreamProvider.overrideWith(
                (ref) => Stream.value(0),
              ),
            ],
            child: _app(
              const Padding(
                padding: EdgeInsets.all(16),
                child: HomeRingCards(),
              ),
              dark: dark,
            ),
          ),
        );
        await t.pumpAndSettle();
        final card = find.byKey(const ValueKey('home_water_scrub'));
        final width = t.getSize(card).width;
        final g = await t.startGesture(
          t.getTopLeft(card) + Offset(4, t.getSize(card).height / 2),
        );
        await g.moveBy(const Offset(20, 0)); // past the drag slop
        await g.moveBy(Offset(width * .55, 0));
        await t.pump();
        expect(find.text('+500 ml'), findsOne);
        await g.up();
        await t.pumpAndSettle();
        expect(await db.waterDao.getWaterForDate(DateTime.now()), 500);
        expect(find.text('500 ml water logged'), findsOne);
        await t.tap(find.text('Undo'));
        await t.pumpAndSettle();
        expect(await db.waterDao.getWaterForDate(DateTime.now()), 0);
      });
    }
  });
}
