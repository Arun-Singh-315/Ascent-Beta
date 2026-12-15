import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/widgets/welcome_back_card.dart';
import 'package:ascent/features/medicine/missed_doses.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TodayActivityItem _item(
  String id, {
  bool overdue = true,
  TodayActivityStatus status = TodayActivityStatus.notStarted,
  String source = 'task',
}) => TodayActivityItem(
  id: id,
  title: 'Thing $id',
  sourceType: source,
  status: status,
  elapsedSecondsToday: 0,
  linkedTaskId: int.tryParse(id),
  categoryTag: 'general',
  isOverdue: overdue,
);

void main() {
  test('missed things are overdue, not done and not medicine', () {
    final missed = missedThings([
      _item('1'),
      _item('2', overdue: false),
      _item('3', status: TodayActivityStatus.done),
      _item('4', source: 'medicine'),
    ]);
    expect(missed.map((a) => a.id), ['1']);
  });

  test('the line counts what waits, and is empty when nothing does', () {
    expect(
      welcomeBackLine(days: 3, things: 6, doses: 5),
      '3 days away · 11 things waiting',
    );
    expect(
      welcomeBackLine(days: 1, things: 1, doses: 0),
      '1 day away · 1 thing waiting',
    );
    expect(welcomeBackLine(days: 4, things: 0, doses: 0), isNull);
  });

  testWidgets('folded until Show, then the counts and four ways forward', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var closed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          todayActivitiesProvider.overrideWith(
            (ref) => Stream.value([_item('1'), _item('2')]),
          ),
          missedDosesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                WelcomeBackCard(
                  days: 3,
                  name: 'Arun',
                  onClose: () => closed = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back, Arun'), findsOneWidget);
    expect(find.text('3 days away · 2 things waiting'), findsOneWidget);
    expect(find.text('Move all to today'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('home_welcome_back_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('2 missed'), findsOneWidget);
    for (final label in [
      'Plan a catch-up',
      'Move all to today',
      'Let them go',
      'Go one by one',
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('home_welcome_back_close')));
    expect(closed, isTrue);
  });
}
