import 'dart:io';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/library/library_providers.dart';
import 'package:ascent/core/library/library_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/library/library_reader.dart';
import 'package:ascent/features/library/library_screen.dart';
import 'package:ascent/features/library/note_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late ProviderContainer container;
  late LibraryService lib;
  late Directory tmp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tmp = await Directory.systemTemp.createTemp('lib_ui');
    lib = LibraryService(db, folder: () async => tmp);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryServiceProvider.overrideWithValue(lib),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    await tmp.delete(recursive: true);
  });

  Future<void> flush(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Widget app(Widget home, {bool dark = false, double scale = 1}) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: home,
        ),
      );

  testWidgets('an empty Library teaches and offers a first step', (t) async {
    await t.pumpWidget(app(const LibraryScreen()));
    await flush(t);
    expect(find.text('Your reading, in one place'), findsOneWidget);
    expect(find.text('Write a note'), findsOneWidget);
  });

  testWidgets('items sit on shelves with a tracker and Continue', (t) async {
    await t.runAsync(() async {
      final a = await lib.addNote(title: 'Kafka', body: 'x', shelf: 'Study');
      await lib.addNote(title: 'Groceries', body: 'y');
      await lib.opened(a);
      await lib.saveProgress(a, position: .5);
    });
    await t.pumpWidget(app(const LibraryScreen()));
    await flush(t);
    expect(find.byKey(const ValueKey('library_continue')), findsOneWidget);
    expect(find.byKey(const ValueKey('library_shelf_Study')), findsOneWidget);
    expect(find.byKey(const ValueKey('library_shelf_none')), findsOneWidget);
    expect(find.text('Reading 1'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('library_status_toRead')));
    await flush(t);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.byKey(const ValueKey('library_shelf_Study')), findsNothing);
  });

  testWidgets('a note saves from the editor', (t) async {
    await t.pumpWidget(app(const NoteEditor()));
    await t.enterText(
      find.byKey(const ValueKey('note_body')),
      '# Weekly review\nWins',
    );
    await t.tap(find.byKey(const ValueKey('note_save')));
    await flush(t);
    final all = await t.runAsync(() => lib.watchAll().first);
    expect(all!.single.title, 'Weekly review');
  });

  for (final dark in [false, true]) {
    testWidgets('the reader shows text, progress and fits 320 px at 2x '
        '(${dark ? 'dark' : 'light'})', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final id = (await t.runAsync(
        () => lib.addNote(
          title: 'Atomic notes',
          body: List.filled(80, 'A ==short== **line** of text.').join('\n'),
        ),
      ))!;
      await t.pumpWidget(app(LibraryReader(id: id), dark: dark, scale: 2));
      await flush(t);
      expect(find.text('Atomic notes'), findsWidgets);
      expect(find.byKey(const ValueKey('reader_progress')), findsOneWidget);
      expect(t.takeException(), isNull);
      final item = await t.runAsync(() => lib.get(id));
      expect(item!.status, 'reading');
      await t.pumpWidget(const SizedBox());
      await flush(t);
    });
  }
}
