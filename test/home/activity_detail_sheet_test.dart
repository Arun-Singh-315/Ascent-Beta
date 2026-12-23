import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/home/widgets/activity_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TodayActivityItem makeItem({bool done = false}) {
    final now = DateTime(2026, 12, 23, 18, 0);
    return TodayActivityItem(
      id: 'task_1',
      title: 'Call mom about Friday dinner',
      kind: ActivityKind.todo,
      status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
      linkedTaskId: 1,
      plannedDate: now,
      scheduledTime: now,
      createdAt: now.subtract(const Duration(hours: 2)),
      priority: 'normal',
      sourceType: 'task',
      categoryTag: 'Personal',
      elapsedSecondsToday: 0,
    );
  }

  testWidgets(
    'Todo detail popup shows clean upfront CRUD and hides raw diagnostics',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AscentTheme.dark(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        showActivityDetailDialog(context, ref, makeItem()),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Call mom about Friday dinner'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('activity_detail_primary')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('activity_detail_edit')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('activity_detail_move')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('activity_detail_delete')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('activity_detail_more')),
        findsOneWidget,
      );
      // Diagnostic noise removed from upfront view.
      expect(find.textContaining('Created:'), findsNothing);
      expect(find.text('Daily Standing'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
    },
  );
}
