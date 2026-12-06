import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/thought_wall/board/thought_board_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.hasStrings') return {'value': false};
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    container.dispose();
    await db.close();
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<int> pumpWith(WidgetTester t, String text, {bool dark = false}) async {
    final id = (await t.runAsync(
      () => db.thoughtDao.insertThought(
        ThoughtTableCompanion.insert(content: text),
      ),
    ))!;
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: const ThoughtBoardScreen(),
        ),
      ),
    );
    await settle(t);
    return id;
  }

  Future<void> unmount(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  for (final dark in [false, true]) {
    testWidgets('swipe left archives a thought, with Undo (dark=$dark)', (
      t,
    ) async {
      final id = await pumpWith(t, 'Ideas for the weekend', dark: dark);
      await t.drag(
        find.byKey(ValueKey('thought_swipe_$id')),
        const Offset(-300, 0),
      );
      await settle(t);
      final row = (await t.runAsync(() => db.thoughtDao.getThoughtById(id)))!;
      expect(row.isArchived, isTrue);
      expect(find.text('Undo'), findsOneWidget);
      expect(t.takeException(), isNull);
      await unmount(t);
    });
  }

  testWidgets('swipe right opens the to-do panel pre-filled', (t) async {
    final id = await pumpWith(t, 'Call the plumber');
    await t.drag(
      find.byKey(ValueKey('thought_swipe_$id')),
      const Offset(300, 0),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('thought_quick_add')), findsOneWidget);
    expect(find.text('Call the plumber'), findsWidgets);
    await unmount(t);
  });
}
