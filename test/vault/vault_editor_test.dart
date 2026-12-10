import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/vault/models/vault_item_model.dart';
import 'package:ascent/features/vault/providers/vault_providers.dart';
import 'package:ascent/features/vault/widgets/vault_item_editor.dart';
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
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'ascent_vault_master_pin_hash_v1':
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      'ascent_vault_master_pin_salt_v1': 'testsalt12345678',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> pump(
    WidgetTester tester,
    VaultCategory kind, {
    Size size = const Size(390, 900),
    double scale = 1,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      VaultItemEditor.show(context, category: kind),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(EditableText),
  );

  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.ensureVisible(field(key));
    await tester.enterText(field(key), text);
    await tester.pump();
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<EditableText>(field(key)).controller.text;

  testWidgets('card number groups in fours; expiry gets its slash', (
    tester,
  ) async {
    await pump(tester, VaultCategory.card);
    await type(tester, 'vault_card_number', '4111111111111111');
    expect(text(tester, 'vault_card_number'), '4111 1111 1111 1111');
    await type(tester, 'vault_expiry', '0829');
    expect(text(tester, 'vault_expiry'), '08/29');
    await type(tester, 'vault_cvv', '12345');
    expect(text(tester, 'vault_cvv'), '1234');
  });

  testWidgets('saving with no name makes one and stores the card', (
    tester,
  ) async {
    await pump(tester, VaultCategory.card);
    await type(tester, 'vault_card_number', '4111111111111111');
    await type(tester, 'vault_bank', 'HDFC Bank');
    final save = find.byKey(const ValueKey('vault_save'));
    await tester.tap(save);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('open'), findsOneWidget);
    final items = await tester.runAsync(
      () => container.read(vaultStorageServiceProvider).getAllItems(),
    );
    expect(items!.single.title, 'HDFC Bank card');
    expect(items.single.fields['cardNumber'], '4111111111111111');
  });

  testWidgets('Aadhaar groups in fours; PAN is upper case', (tester) async {
    await pump(tester, VaultCategory.idDoc);
    await type(tester, 'vault_id_number', '234567890123');
    expect(text(tester, 'vault_id_number'), '2345 6789 0123');
    await tester.tap(find.byKey(const ValueKey('vault_id_PAN Card')));
    await tester.pump();
    await type(tester, 'vault_id_number', 'abcde1234f');
    expect(text(tester, 'vault_id_number'), 'ABCDE1234F');
  });

  for (final kind in VaultCategory.values) {
    for (final dark in [false, true]) {
      testWidgets('${kind.name} fits 320 px at 2x (dark $dark)', (
        tester,
      ) async {
        await pump(
          tester,
          kind,
          size: const Size(320, 700),
          scale: 2,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
