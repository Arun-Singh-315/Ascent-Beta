import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_parser.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/finance/fin_sms_sync.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/money_sources_screen.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeSms implements SmsGateway {
  bool allowed = false;
  bool willAllow = true;
  int requests = 0;
  final rows = <SmsRow>[];

  @override
  Future<bool> granted() async => allowed;

  @override
  Future<bool> request() async {
    requests++;
    allowed = willAllow;
    return allowed;
  }

  @override
  Future<List<SmsRow>> inbox({required DateTime since, int limit = 500}) async {
    final out = rows.where((r) => r.date.isAfter(since)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return out.take(limit).toList();
  }
}

final _now = DateTime(2026, 12, 5, 10);

SmsRow _pay(int id, int rupees, DateTime at, {String to = 'SWIGGY'}) => SmsRow(
  '$id',
  'VM-HDFCBK',
  'Sent Rs.$rupees.00\nFrom HDFC Bank A/C *1234\nTo $to\nOn ${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}/26\nRef ${433700000000 + id}',
  at,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeSms sms;
  late FinEngine engine;
  late FinSmsSync sync;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    sms = FakeSms();
    engine = FinEngine(db, clock: () => _now);
    sync = FinSmsSync(db, engine, sms, prefs, clock: () => _now);
  });
  tearDown(() => db.close());

  Future<int> txnCount() async =>
      (await db.select(db.financeTransactionTable).get()).length;

  test('saying no to the permission changes nothing', () async {
    sms.willAllow = false;
    sms.rows.add(_pay(1, 250, _now.subtract(const Duration(days: 1))));
    expect(await sync.turnOn(days: 90), isNull);
    expect(FinSmsSync.isOn(prefs), isFalse);
    expect(await sync.state(), isNull);
    expect(await txnCount(), 0);
  });

  test(
    'turning on imports only the chosen history, then remembers where it stopped',
    () async {
      sms.rows.addAll([
        _pay(1, 100, _now.subtract(const Duration(days: 200))), // too old
        _pay(2, 250, _now.subtract(const Duration(days: 20))),
        _pay(3, 300, _now.subtract(const Duration(days: 2))),
      ]);
      final r = await sync.turnOn(days: 90);
      expect(r!.created, 2);
      expect(FinSmsSync.isOn(prefs), isTrue);
      final s = await sync.state();
      expect(s!.enabled, isTrue);
      expect(s.checkpoint, _now.subtract(const Duration(days: 2)));
      expect(s.lastFound, 2);

      // Nothing new: nothing changes.
      expect((await sync.sync()).created, 0);
      // A new message arrives.
      sms.rows.add(_pay(4, 180, _now.subtract(const Duration(minutes: 5))));
      expect((await sync.sync()).created, 1);
      expect(await txnCount(), 3);
    },
  );

  test('a long history is read in pages', () async {
    for (var i = 0; i < 1203; i++) {
      sms.rows.add(
        _pay(i, 10 + i, _now.subtract(Duration(minutes: 3 * (1203 - i)))),
      );
    }
    final r = await sync.turnOn(days: 30);
    expect(r!.read, 1203);
    expect(await txnCount(), 1203);
  });

  test('two syncs at once share one run', () async {
    sms.rows.add(_pay(1, 250, _now.subtract(const Duration(hours: 1))));
    await sync.turnOn(days: 30);
    sms.rows.add(_pay(2, 300, _now.subtract(const Duration(minutes: 1))));
    final both = await Future.wait([sync.sync(), sync.sync()]);
    expect(identical(both[0], both[1]), isTrue);
    expect(await txnCount(), 2);
  });

  test('a revoked permission is reported, not crashed on', () async {
    await sync.turnOn(days: 30);
    sms.allowed = false;
    final r = await sync.sync();
    expect(r.error, 'SMS permission is off');
    expect((await sync.state())!.lastError, 'SMS permission is off');
  });

  test(
    'turn off and forget: text gone, payments stay, no duplicates when back on',
    () async {
      sms.rows.addAll([
        _pay(1, 250, _now.subtract(const Duration(days: 3))),
        // Not sure enough alone (no account, no bank): waits for review.
        SmsRow('2', 'VM-SHOPPR', 'Paid Rs.99 to store', _fixed),
      ]);
      await sync.turnOn(days: 30);
      expect(await txnCount(), 1);
      expect(await engine.openReviews(), hasLength(1));

      await sync.turnOff(forget: true);
      expect(FinSmsSync.isOn(prefs), isFalse);
      final raw = await db.select(db.finRawEventTable).get();
      expect(raw.every((r) => r.body.isEmpty), isTrue);
      expect(await engine.openReviews(), isEmpty);
      expect(await txnCount(), 1, reason: 'recorded payments stay');

      await sync.turnOn(days: 30);
      expect(
        await txnCount(),
        1,
        reason: 'the same messages are not imported again',
      );
    },
  );

  test('message text is encrypted at rest and still re-readable', () async {
    final cipher = AesFinCipher(
      Uint8List.fromList(List.generate(32, (i) => i)),
    );
    final broken = FinEngine(
      db,
      cipher: cipher,
      parser: _Exploding(),
      clock: () => _now,
    );
    const body =
        'Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 03/12/26 Ref 433712345678';
    await broken.ingest(
      FinRawInput(
        source: FinSource.sms,
        sourceRecordId: 'sms:1',
        sender: 'VM-HDFCBK',
        body: body,
        receivedAt: _now,
      ),
    );
    final stored = (await db.select(db.finRawEventTable).get()).single.body;
    expect(stored, startsWith('g1:'));
    expect(stored, isNot(contains('SWIGGY')));
    expect(cipher.open(stored), body);
    // A retry with a working parser reads the sealed text.
    expect(
      await FinEngine(db, cipher: cipher, clock: () => _now).retryFailed(),
      1,
    );
    expect(await txnCount(), 1);
  });

  test('old message text is cleared; what was read stays', () async {
    sms.rows.add(_pay(1, 250, _now.subtract(const Duration(days: 120))));
    sms.rows.add(_pay(2, 300, _now.subtract(const Duration(days: 10))));
    await sync.turnOn(days: 180);
    final raw = {
      for (final r in await db.select(db.finRawEventTable).get())
        r.sourceRecordId: r,
    };
    expect(raw['sms:1']!.body, isEmpty);
    expect(raw['sms:2']!.body, isNotEmpty);
    expect(await txnCount(), 2);
  });

  group('the Automatic money screen', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(
      WidgetTester tester, {
      bool dark = false,
      double scale = 1,
    }) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            smsGatewayProvider.overrideWithValue(sms),
            finCipherProvider.overrideWith(
              (ref) async => const PlainFinCipher(),
            ),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(
                c,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const MoneySourcesScreen(),
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> done(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('off → Turn on → on, with a payment to check', (tester) async {
      sms.rows.addAll([
        _pay(1, 250, DateTime.now().subtract(const Duration(days: 2))),
        SmsRow(
          '2',
          'VM-SHOPPR',
          'Paid Rs.99 to store',
          DateTime.now().subtract(const Duration(days: 1)),
        ),
      ]);
      await pump(tester);
      String smsStatus() => tester
          .widget<Text>(find.byKey(const ValueKey('money_sms_status')))
          .data!;
      expect(smsStatus(), 'Off');
      expect(find.byKey(const ValueKey('money_review_empty')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('money_sms_turn_on')));
      await settle(tester);
      expect(sms.requests, 1);
      expect(smsStatus(), startsWith('On · checked'));
      expect(find.byKey(const ValueKey('money_sms_check')), findsOneWidget);
      expect(find.text('To check · 1'), findsOneWidget);
      // Swipe left to ignore.
      final row = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              'money_review_swipe_',
            ),
      );
      await tester.drag(row, const Offset(-320, 0));
      await settle(tester);
      expect(find.byKey(const ValueKey('money_review_empty')), findsOneWidget);
      await done(tester);
    });

    testWidgets('fits 320 px at text scale 2 in dark', (tester) async {
      await pump(tester, dark: true, scale: 2);
      tester.view.physicalSize = const Size(320, 1400);
      await settle(tester);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  });
}

final _fixed = DateTime(2026, 12, 4, 10);

class _Exploding extends FinParser {
  @override
  FinParsed? parse({
    required String body,
    required DateTime receivedAt,
    String sender = '',
  }) => throw StateError('boom');
}
