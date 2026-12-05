import 'dart:io';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_gmail_sync.dart';
import 'package:ascent/core/finance/fin_providers.dart';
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

class FakeGmail implements GmailGateway {
  FakeGmail({this.available = true});
  @override
  final bool available;
  bool allow = true;
  bool offline = false;
  bool expired = false;
  bool disconnected = false;
  final mail = <GmailMessage>[];
  final queries = <String>[];

  @override
  Future<String?> connect() async {
    expired = false;
    return allow ? 'arun@example.com' : null;
  }

  @override
  Future<void> disconnect() async => disconnected = true;

  void _check() {
    if (offline) throw const SocketException('offline');
    if (expired) throw GmailSignInNeeded();
  }

  @override
  Future<({List<String> ids, String? next})> list(
    String query, {
    String? page,
  }) async {
    _check();
    queries.add(query);
    final after = int.parse(
      RegExp(r'after:(\d+)').firstMatch(query)!.group(1)!,
    );
    final hits =
        mail.where((m) => m.at.millisecondsSinceEpoch ~/ 1000 >= after).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    final start = page == null ? 0 : int.parse(page);
    final slice = hits.skip(start).take(100).toList();
    return (
      ids: [for (final m in slice) m.id],
      next: start + 100 < hits.length ? '${start + 100}' : null,
    );
  }

  @override
  Future<GmailMessage> get(String id) async {
    _check();
    return mail.firstWhere((m) => m.id == id);
  }
}

final _now = DateTime(2026, 12, 5, 18);

GmailMessage _alert(
  String id,
  int rupees,
  DateTime at, {
  String to = 'SWIGGY',
  String ref = '433712345678',
}) => GmailMessage(
  id,
  'HDFC Bank InstaAlerts <alerts@hdfcbank.net>',
  'You have done a UPI txn. Check details!',
  'Dear Customer, Rs.$rupees.00 has been debited from account **1234 to VPA x@icici $to on ${at.day.toString().padLeft(2, '0')}-12-26. Your UPI transaction reference number is $ref.',
  at,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeGmail gmail;
  late FinEngine engine;
  late FinGmailSync sync;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    gmail = FakeGmail();
    engine = FinEngine(db, clock: () => _now);
    sync = FinGmailSync(db, engine, gmail, prefs, clock: () => _now);
  });
  tearDown(() => db.close());

  Future<int> txns() async =>
      (await db.select(db.financeTransactionTable).get()).length;

  test('saying no to Google changes nothing', () async {
    gmail.allow = false;
    expect(await sync.turnOn(days: 90), isNull);
    expect(FinGmailSync.isOn(prefs), isFalse);
    expect(await sync.state(), isNull);
  });

  test(
    'reads bank alert emails in the chosen range; offers are ignored',
    () async {
      gmail.mail.addAll([
        _alert('a', 250, DateTime(2026, 12, 3, 13), ref: '433700000001'),
        _alert(
          'b',
          400,
          DateTime(2026, 11, 20, 9),
          to: 'ZOMATO',
          ref: '433700000002',
        ),
        _alert('old', 999, DateTime(2026, 6, 1), ref: '433700000003'),
        GmailMessage(
          'promo',
          'HDFC Bank <offers@hdfcbank.net>',
          'Pre-approved loan of up to Rs 5,00,000',
          'Apply now and get Rs 5,00,000 credited instantly',
          DateTime(2026, 12, 4),
        ),
      ]);
      final r = (await sync.turnOn(days: 30))!;
      expect(r.created, 2);
      expect(await txns(), 2);
      expect(sync.account, 'arun@example.com');
      expect(gmail.queries.single, contains('-in:spam'));
      // Nothing new: nothing changes.
      expect((await sync.sync()).created, 0);
      expect(await txns(), 2);
    },
  );

  test('an email and the SMS for one payment count once', () async {
    await engine.ingest(
      FinRawInput(
        source: FinSource.sms,
        sourceRecordId: 's1',
        sender: 'VM-HDFCBK',
        body:
            'Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 03/12/26\nRef 433712345678',
        receivedAt: DateTime(2026, 12, 3, 13),
      ),
    );
    gmail.mail.add(_alert('a', 250, DateTime(2026, 12, 3, 13, 2)));
    final r = (await sync.turnOn(days: 30))!;
    expect(r.linked, 1);
    expect(await txns(), 1);
  });

  test('offline: nothing breaks, it tries again next time', () async {
    await sync.turnOn(days: 30);
    gmail.offline = true;
    gmail.mail.add(_alert('a', 250, DateTime(2026, 12, 3, 13)));
    final r = await sync.sync();
    expect(r.error, 'Offline · will try again');
    expect((await sync.state())!.lastError, 'Offline · will try again');
    gmail.offline = false;
    expect((await sync.sync()).created, 1);
  });

  test('sign-in expired: asks again, then carries on', () async {
    await sync.turnOn(days: 30);
    gmail.expired = true;
    gmail.mail.add(_alert('a', 250, DateTime(2026, 12, 3, 13)));
    expect((await sync.sync()).error, 'Sign in to Gmail again');
    final r = (await sync.reconnect())!;
    expect(r.created, 1);
    expect((await sync.state())!.lastError, isNull);
  });

  test('a long history is read a slice at a time', () async {
    for (var i = 0; i < 450; i++) {
      gmail.mail.add(
        _alert(
          'm$i',
          10 + i,
          _now.subtract(Duration(minutes: 20 * (450 - i))),
          ref: '${433700100000 + i}',
        ),
      );
    }
    final first = (await sync.turnOn(days: 30))!;
    expect(first.read, FinGmailSync.perSync);
    final second = await sync.sync();
    expect(first.read + second.read, greaterThanOrEqualTo(450));
    expect(await txns(), 450);
  });

  test('disconnect tells Google, and can forget what was read', () async {
    gmail.mail.add(_alert('a', 250, DateTime(2026, 12, 3, 13)));
    await sync.turnOn(days: 30);
    await sync.turnOff(forget: true);
    expect(gmail.disconnected, isTrue);
    expect(FinGmailSync.isOn(prefs), isFalse);
    expect(sync.account, isNull);
    expect(
      (await db.select(db.finRawEventTable).get()).every((r) => r.body.isEmpty),
      isTrue,
    );
    expect(await txns(), 1);
  });

  group('the Gmail card', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(WidgetTester tester, FakeGmail g) async {
      tester.view.physicalSize = const Size(390, 2600);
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
            gmailGatewayProvider.overrideWithValue(g),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: const MoneySourcesScreen(),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('hidden when this build has no Google setup', (tester) async {
      await pump(tester, FakeGmail(available: false));
      expect(find.byKey(const ValueKey('money_gmail_card')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Connect Gmail signs in and reads', (tester) async {
      gmail.mail.add(
        _alert('a', 250, DateTime.now().subtract(const Duration(days: 1))),
      );
      await pump(tester, gmail);
      await tester.tap(find.byKey(const ValueKey('money_gmail_connect')));
      await settle(tester);
      expect(find.text('Gmail · arun@example.com'), findsOneWidget);
      expect(find.byKey(const ValueKey('money_gmail_check')), findsOneWidget);
      expect(find.text('1 new payment'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
