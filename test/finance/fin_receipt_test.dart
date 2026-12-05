import 'dart:io';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_photo_import.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/finance/fin_receipt.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/money_review.dart';
import 'package:ascent/features/money/money_sources_screen.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

// What on-phone text recognition returns for common photos (made up).
const gpay = '''
₹250
Paid to
Swiggy
swiggy@icici
Completed
5 Dec 2026, 1:05 pm
UPI transaction ID
433712345678
To: SWIGGY
From: Arun (HDFC Bank ••1234)
Google transaction ID
CICAgOCt1aXbXQ''';

const phonepe = '''
Transaction Successful
05:12 pm on 04 Dec 2026
Paid to
Rapido Bike Taxi
₹ 96
Transaction ID
T2612041712345678901
UTR: 433798761234
Debited from
XXXXXXXX1234''';

const restaurant = '''
THE CHAI ROOM
12 MG Road, Bengaluru
GSTIN 29ABCDE1234F1Z5
Tax Invoice
Date: 03/12/2026 Time: 20:14
Masala Chai 2 x 60.00 120.00
Veg Sandwich 1 x 180.00 180.00
Sub Total 300.00
CGST 2.5% 7.50
SGST 2.5% 7.50
Grand Total ₹315.00
Thank you! Visit again''';

const grocery = '''
FreshMart Supermarket
Bill No 88231
Milk 1L 64.00
Bread 45.00
Eggs 12 96.00
Rice 5kg 412.00
TOTAL 617.00
Paid by UPI''';

const failed = '''
Payment failed
₹1,499 to Airtel
Money will be refunded if debited
4 Dec 2026''';

const received = '''
₹500
Received from
Priya Nair
Completed
2 Dec 2026, 7:40 pm
UPI transaction ID 433700005555''';

class FakeReader implements ReceiptReader {
  FakeReader(this.texts);
  final Map<String, String> texts;
  @override
  Future<String> read(String imagePath) async {
    final t = texts[imagePath.split('/').last];
    if (t == null) throw StateError('unreadable');
    return t;
  }

  @override
  Future<void> close() async {}
}

class FakePicker implements PhotoPicker {
  List<String> next = const [];
  @override
  Future<List<String>> pick() async => next;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  const p = FinReceiptParser();
  final now = DateTime(2026, 12, 5, 18);

  group('reading photos', () {
    test('a Google Pay screenshot', () {
      final r = p.parse(body: gpay, receivedAt: now)!;
      expect(r.amountMinor, 25000);
      expect(r.direction, FinDirection.debit);
      expect(r.merchantRaw, 'Swiggy');
      expect(r.refId, '433712345678');
      expect(r.occurredAt, DateTime(2026, 12, 5, 13, 5));
    });

    test('a PhonePe screenshot: the UTR, not the long transaction id', () {
      final r = p.parse(body: phonepe, receivedAt: now)!;
      expect(r.amountMinor, 9600);
      expect(r.merchantRaw, 'Rapido Bike Taxi');
      expect(r.refId, '433798761234');
      expect(r.occurredAt, DateTime(2026, 12, 4, 17, 12));
    });

    test('a restaurant bill: the grand total, not the subtotal or tax', () {
      final r = p.parse(body: restaurant, receivedAt: now)!;
      expect(r.amountMinor, 31500);
      expect(r.merchantRaw, 'THE CHAI ROOM');
      expect(r.occurredAt, DateTime(2026, 12, 3, 20, 14));
    });

    test('a grocery bill without a currency sign', () {
      final r = p.parse(body: grocery, receivedAt: now)!;
      expect(r.amountMinor, 61700);
      expect(r.merchantRaw, 'FreshMart Supermarket');
    });

    test('a failed payment and money received', () {
      expect(p.parse(body: failed, receivedAt: now)!.kind, FinKind.failed);
      final r = p.parse(body: received, receivedAt: now)!;
      expect(r.direction, FinDirection.credit);
      expect(r.kind, FinKind.income);
      expect(r.merchantRaw, 'Priya Nair');
      expect(r.amountMinor, 50000);
    });

    test('text with no amount is nothing', () {
      expect(
        p.parse(body: 'A photo of a sunset\nBeach, Goa', receivedAt: now),
        isNull,
      );
      expect(p.parse(body: '', receivedAt: now), isNull);
    });
  });

  group('photos in the engine', () {
    late AppDatabase db;
    late FinEngine engine;
    late Directory dir;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = AppDatabase.forTesting(NativeDatabase.memory());
      engine = FinEngine(db, clock: () => now);
      dir = await Directory.systemTemp.createTemp('photos');
    });
    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    Future<String> photo(
      String name, [
      List<int> bytes = const [1, 2, 3],
    ]) async {
      final f = File('${dir.path}/$name');
      await f.writeAsBytes([...bytes, name.length]);
      return f.path;
    }

    Future<int> txns() async =>
        (await db.select(db.financeTransactionTable).get()).length;

    test('a new photo always waits for review', () async {
      final r = await engine.ingest(
        FinRawInput(
          source: FinSource.receipt,
          sourceRecordId: 'p1',
          sender: 'Photo',
          body: restaurant,
          receivedAt: now,
        ),
      );
      expect(r.outcome, FinOutcome.review);
      expect((await engine.openReviews()).single.reason, 'fromPhoto');
      expect(await txns(), 0);
    });

    test(
      'a screenshot of a payment the bank SMS already gave joins it',
      () async {
        await engine.ingest(
          FinRawInput(
            source: FinSource.sms,
            sourceRecordId: 's1',
            sender: 'VM-HDFCBK',
            body:
                'Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 05/12/26 Ref 433712345678',
            receivedAt: DateTime(2026, 12, 5, 13, 6),
          ),
        );
        final r = await engine.ingest(
          FinRawInput(
            source: FinSource.receipt,
            sourceRecordId: 'p1',
            sender: 'Photo',
            body: gpay,
            receivedAt: now,
          ),
        );
        expect(r.outcome, FinOutcome.linked);
        expect(await txns(), 1);
        expect(await engine.openReviews(), isEmpty);
      },
    );

    test('the bank SMS arriving after the photo clears it from review', () async {
      await engine.ingest(
        FinRawInput(
          source: FinSource.receipt,
          sourceRecordId: 'p1',
          sender: 'Photo',
          body: phonepe,
          receivedAt: now,
        ),
      );
      expect(await engine.openReviews(), hasLength(1));
      await engine.ingest(
        FinRawInput(
          source: FinSource.sms,
          sourceRecordId: 's1',
          sender: 'VM-HDFCBK',
          body:
              'Sent Rs.96.00 From HDFC Bank A/C *1234 To RAPIDO On 04/12/26 Ref 433798761234',
          receivedAt: DateTime(2026, 12, 4, 17, 13),
        ),
      );
      expect(await txns(), 1);
      expect(await engine.openReviews(), isEmpty);
    });

    test(
      'import: same photo twice is read once; unreadable photos are counted',
      () async {
        final a = await photo('bill.jpg');
        final b = await photo('blurry.jpg', [9, 9]);
        final reader = FakeReader({'bill.jpg': restaurant});
        final picker = FakePicker()..next = [a, b];
        final imp = FinPhotoImport(
          db,
          engine,
          picker,
          reader,
          clock: () => now,
        );
        final r1 = (await imp.pickAndRead())!;
        expect(r1.toCheck, 1);
        expect(r1.unreadable, 1);
        final r2 = await imp.readAll([a]);
        expect(r2.again, 1);
        expect(await engine.openReviews(), hasLength(1));
        expect(await imp.count(), 1);
        picker.next = const [];
        expect(await imp.pickAndRead(), isNull, reason: 'picked nothing');
        await engine.forgetSource(FinSource.receipt);
        expect(await imp.count(), 0);
        expect(await engine.openReviews(), isEmpty);
      },
    );
  });

  group('screens', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    late Directory dir;
    late FakePicker picker;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      dir = await Directory.systemTemp.createTemp('photos');
      picker = FakePicker();
    });
    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(390, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            finCipherProvider.overrideWith(
              (ref) async => const PlainFinCipher(),
            ),
            photoPickerProvider.overrideWithValue(picker),
            receiptReaderProvider.overrideWithValue(
              FakeReader({'bill.jpg': restaurant}),
            ),
          ],
          child: MaterialApp(theme: AscentTheme.light(), home: home),
        ),
      );
      await settle(tester);
    }

    testWidgets('Choose photos reads them and offers to check', (tester) async {
      final f = File('${dir.path}/bill.jpg');
      await tester.runAsync(() => f.writeAsBytes([1, 2, 3]));
      picker.next = [f.path];
      await pump(tester, const MoneySourcesScreen());
      await tester.ensureVisible(
        find.byKey(const ValueKey('money_photos_choose')),
      );
      await tester.tap(find.byKey(const ValueKey('money_photos_choose')));
      await settle(tester);
      expect(find.text('1 to check'), findsOneWidget);
      expect(find.text('Check'), findsOneWidget);
      expect(find.textContaining('Last read'), findsOneWidget);
      expect(find.text('To check · 1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Edit and add records it and opens it to fix', (tester) async {
      await tester.runAsync(
        () => FinEngine(db).ingest(
          FinRawInput(
            source: FinSource.receipt,
            sourceRecordId: 'p1',
            sender: 'Photo',
            body: restaurant,
            receivedAt: DateTime.now(),
          ),
        ),
      );
      await pump(tester, const MoneyReviewScreen());
      expect(
        find.text('Read from a photo. Check the amount before adding it.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('money_review_edit')));
      await settle(tester);
      expect(
        await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ),
        hasLength(1),
      );
      expect(find.text('Update Transaction'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
