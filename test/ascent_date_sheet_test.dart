import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('date sheet: Tomorrow then Done returns tomorrow '
        '(${dark ? 'dark' : 'light'})', (t) async {
      DateTime? got;
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: Builder(
            builder: (c) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    final now = DateTime.now();
                    got = await showAscentDatePicker(
                      context: c,
                      initialDate: now,
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 365)),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('date_quick_Tomorrow')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('date_sheet_done')));
      await t.pumpAndSettle();
      final n = DateTime.now().add(const Duration(days: 1));
      expect(got, DateTime(n.year, n.month, n.day));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('time sheet: Evening 6 then Done; Cancel returns null', (
    t,
  ) async {
    TimeOfDay? got;
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  calls++;
                  got = await showAscentTimePicker(
                    context: c,
                    initialTime: const TimeOfDay(hour: 9, minute: 0),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('time_quick_Evening 6')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('date_sheet_done')));
    await t.pumpAndSettle();
    expect(got, const TimeOfDay(hour: 18, minute: 0));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('date_sheet_cancel')));
    await t.pumpAndSettle();
    expect(calls, 2);
    expect(got, isNull);
  });
}
