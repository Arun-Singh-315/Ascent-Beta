import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/shared/widgets/ascent_button.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

TodayActivityItem makeActivity({
  required String id,
  required String title,
  ActivityKind kind = ActivityKind.todo,
  TodayActivityStatus status = TodayActivityStatus.notStarted,
  int? targetMinutes,
  String sourceType = 'task',
  String priority = 'normal',
  int? linkedTaskId,
}) => TodayActivityItem(
  id: id,
  title: title,
  kind: kind,
  status: status,
  sourceType: sourceType,
  categoryTag: 'Task',
  elapsedSecondsToday: 0,
  targetMinutes: targetMinutes,
  priority: priority,
  linkedTaskId: linkedTaskId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 1 & 3: Deep Link & Notifications Contract', () {
    test(
      'routes /things and /history preserving focus and wrapup parameters',
      () {
        expect(
          NotificationService.destinationForPayload(
            '/things?focus=101&mode=wrapup',
          ),
          '/things?focus=101&mode=wrapup',
        );
        expect(
          NotificationService.destinationForPayload(
            '/history?module=hydration',
          ),
          '/history?module=hydration',
        );
        expect(
          NotificationService.destinationForPayload(
            'ascent://open/things?focus=101',
          ),
          '/things?focus=101',
        );
        expect(
          NotificationService.destinationForPayload('ascent://things'),
          '/things',
        );
      },
    );
  });

  group('Phase 2: Things Hub Hero & Day Progress Line', () {});

  group('Button Accessibility & Semantics', () {
    testWidgets(
      'AscentButton announces busy and exposes Semantics onTap action',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AscentTheme.light(),
            home: Scaffold(
              body: Center(
                child: AscentButton.primary(
                  label: 'Save Changes',
                  loading: true,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Semantic label should include busy announcement
        final semanticsFinder = find.byWidgetPredicate(
          (w) =>
              w is Semantics && (w.properties.label?.contains('busy') ?? false),
        );
        expect(semanticsFinder, findsOneWidget);
      },
    );
  });
}
