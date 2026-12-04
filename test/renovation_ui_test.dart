import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/ai_assistant/ai_assistant_screen.dart';
import 'package:ascent/shared/widgets/message_composer.dart';
import 'package:ascent/features/money/money_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SharedPreferences prefs;
  setUp(() async {
    for (final weight in [
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
      FontWeight.w800,
    ]) {
      GoogleFonts.plusJakartaSans(fontWeight: weight);
      GoogleFonts.jetBrainsMono(fontWeight: weight);
    }
    await GoogleFonts.pendingFonts();
    SharedPreferences.setMockInitialValues({
      'feature_guide_v1_Money & Budgets': true,
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.taskDao.watchAllTasks().first;
  });
  tearDown(() async => db.close());
  Widget wrap(Widget child, {bool dark = false, double scale = 1}) =>
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          recentThoughtsStreamProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 844),
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(body: child),
          ),
        ),
      );
  testWidgets(
    'shared composer has 48dp semantic send, multiline input and disabled state in both themes',
    (tester) async {
      final controller = TextEditingController();
      String? sent;
      for (final dark in [false, true]) {
        controller.clear();
        await tester.pumpWidget(
          wrap(
            MessageComposer(
              controller: controller,
              hint: 'Write a thought...',
              onSend: (value) => sent = value,
            ),
            dark: dark,
            scale: 1.5,
          ),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('message_composer_send'))),
          const Size(48, 48),
        );
        // Nothing to send yet: the send button stays hidden.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('message_composer_send')),
            matching: find.byType(IconButton),
          ),
          findsNothing,
        );
        await tester.enterText(find.byType(TextField), 'Line one\n🙂 Line two');
        await tester.pump();
        await tester.tap(find.byTooltip('Send message'));
        expect(sent, 'Line one\n🙂 Line two');
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
  testWidgets(
    'Riya expense is not saved until confirmation, repeated confirm cannot duplicate',
    (tester) async {
      await tester.pumpWidget(wrap(const AiAssistantScreen()));
      await tester.pump();
      await tester.enterText(
        find.byType(TextField),
        'Add 200 rupees for coffee',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      expect(find.text('Save'), findsOneWidget);
      await tester.runAsync(() async {
        expect(await db.financeDao.watchAllTransactions().first, isEmpty);
      });
      // Two quick taps must still save one expense.
      await tester.tap(find.text('Save'));
      await tester.tap(find.text('Save'), warnIfMissed: false);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.runAsync(() async {
        expect(await db.financeDao.watchAllTransactions().first, hasLength(1));
      });
      expect(find.textContaining('Added ₹200.00'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 20));
    },
);
  testWidgets(
    'Money has one expense primary and no empty or appbar duplicate',
    (tester) async {
      await tester.pumpWidget(wrap(const MoneyScreen()));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      // One Add button; the empty state offers the same, once.
      expect(find.byKey(const ValueKey('money_add')), findsOneWidget);
      expect(find.text('Add an expense'), findsOneWidget);
      expect(find.byTooltip('Record Expense'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 20));
    },
  );
}
