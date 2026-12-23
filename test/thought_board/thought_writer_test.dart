import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/thought_wall/board/thought_board_screen.dart';
import 'package:ascent/features/thought_wall/writer/thought_writer_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home, {double scale = 1}) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(EditableText),
  );

  testWidgets('a draft survives leaving; Save hands back text and pin', (
    tester,
  ) async {
    WrittenThought? result;
    await pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showThoughtWriter(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(field('writer_text'), 'A long idea about the trip');
    await tester.pump();
    // Leave without saving: the draft is kept.
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester);
    expect(result, isNull);

    await tester.tap(find.text('open'));
    await settle(tester);
    expect(
      tester.widget<EditableText>(field('writer_text')).controller.text,
      'A long idea about the trip',
    );
    await tester.tap(find.byKey(const ValueKey('writer_pin')));
    await tester.pump();
    expect(find.byKey(const ValueKey('writer_pinned')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('writer_save')));
    await settle(tester);
    expect(result?.text, 'A long idea about the trip');
    expect(result?.pinned, isTrue);
    expect(prefs.getString('thought_writer_draft_v1'), isNull);
  });

  testWidgets(
    'Full-page editor from Settings carries text and saves pinned thought',
    (tester) async {
      await pump(tester, const ThoughtBoardScreen());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('board_settings')));
      await settle(tester);
      await tester.tap(find.text('Full-page editor'));
      await settle(tester);
      await tester.enterText(field('writer_text'), 'Plan for the new year');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('writer_pin')));
      await tester.tap(find.byKey(const ValueKey('writer_save')));
      await settle(tester);
      final saved = await tester.runAsync(
        () => db.select(db.thoughtTable).get(),
      );
      expect(saved!.single.content, 'Plan for the new year');
      expect(saved.single.isPinned, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('the writer fits 320 px at 2x', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    await pump(tester, const ThoughtWriterScreen(), scale: 2);
    tester.view.physicalSize = const Size(320, 640);
    await settle(tester);
    expect(tester.takeException(), isNull);
  });
}
