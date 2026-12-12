import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/home/widgets/activity_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a to-do’s details show Delete without hunting for it', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showActivityDetailDialog(
                  context,
                  ref,
                  TodayActivityItem(
                    id: 'task:1',
                    title: 'Buy milk',
                    sourceType: 'task',
                    status: TodayActivityStatus.notStarted,
                    elapsedSecondsToday: 0,
                    categoryTag: 'general',
                    linkedTaskId: 1,
                    plannedDate: DateTime.now(),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('activity_detail_delete')),
      findsOneWidget,
    );
  });
}
