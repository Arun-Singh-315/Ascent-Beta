import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_notification_sync.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/finance/fin_sms_sync.dart';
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

import 'fin_sms_sync_test.dart' show FakeSms;

class FakeAlerts implements AlertGateway {
  bool allowed = false;
  bool capturing = false;
  int settingsOpened = 0;
  final queue = <AppAlert>[];

  @override
  Future<bool> access() async => allowed;

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<void> setCapture(bool on) async {
    capturing = on;
    if (!on) queue.clear();
  }

  @override
  Future<List<PaymentApp>> installed() async => const [
    PaymentApp('com.google.android.apps.nbu.paisa.user', 'Google Pay'),
    PaymentApp('com.phonepe.app', 'PhonePe'),
  ];

  @override
  Future<List<AppAlert>> drain() async {
    final out = [...queue];
    queue.clear();
    return out;
  }
}

final _now = DateTime(2026, 12, 5, 10);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeAlerts alerts;
  late FinEngine engine;
  late FinNotificationSync sync;
  var n = 0;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    alerts = FakeAlerts();
    engine = FinEngine(db, clock: () => _now);
    sync = FinNotificationSync(db, engine, alerts, prefs, clock: () => _now);
  });
  tearDown(() => db.close());

  AppAlert alert(String body, DateTime at, {String app = 'Google Pay'}) =>
      AppAlert('a${n++}', app, body, at);
  Future<int> txnCount() async =>
      (await db.select(db.financeTransactionTable).get()).length;

  test(
    'turning on without access sends the user to Android settings',
    () async {
      expect(await sync.turnOn(), AlertsTurnOn.needsAccess);
      expect(alerts.settingsOpened, 1);
      expect(alerts.capturing, isTrue);
      expect(FinNotificationSync.isOn(prefs), isTrue);
      final r = await sync.sync();
      expect(r.error, 'Notification access is off');
    },
  );

  test('with access, captured alerts become payments', () async {
    alerts.allowed = true;
    expect(await sync.turnOn(), AlertsTurnOn.on);
    alerts.queue.addAll([
      alert('₹250 paid to Swiggy', _now.subtract(const Duration(hours: 2))),
      alert(
        '₹500 received. Rahul Sharma paid you',
        _now.subtract(const Duration(hours: 1)),
      ),
      alert('Get ₹50 cashback on your next bill payment', _now),
    ]);
    final r = await sync.sync();
    expect(r.created, 2);
    expect(r.ignored, 1);
    expect(await txnCount(), 2);
    expect((await sync.state())!.lastFound, 2);
    // The queue was emptied: nothing twice.
    expect((await sync.sync()).read, 0);
  });

  test('an app alert and the bank SMS for one payment count once', () async {
    alerts.allowed = true;
    await sync.turnOn();
    final at = _now.subtract(const Duration(minutes: 30));
    alerts.queue.add(
      alert('Paid ₹180 to Rapido. Payment successful', at, app: 'PhonePe'),
    );
    await sync.sync();
    final sms = FakeSms()..allowed = true;
    sms.rows.add(
      SmsRow(
        '1',
        'VM-HDFCBK',
        'Sent Rs.180.00\nFrom HDFC Bank A/C *1234\nTo RAPIDO\nOn 05/12/26\nRef 433700012345',
        at.add(const Duration(minutes: 1)),
      ),
    );
    await FinSmsSync(
      db,
      engine,
      sms,
      prefs,
      clock: () => _now,
    ).turnOn(days: 30);
    expect(await txnCount(), 1);
    final links = await db.select(db.finExtractionTable).get();
    expect(links.map((l) => l.source).toSet(), {'notification', 'sms'});
  });

  test('the same alert posted twice (an update) counts once', () async {
    alerts.allowed = true;
    await sync.turnOn();
    final at = _now.subtract(const Duration(minutes: 5));
    alerts.queue.addAll([
      alert('₹250 paid to Swiggy', at),
      alert('₹250 paid to Swiggy', at.add(const Duration(seconds: 3))),
    ]);
    await sync.sync();
    expect(await txnCount(), 1);
  });

  test('turning off stops capturing; forget clears the text', () async {
    alerts.allowed = true;
    await sync.turnOn();
    alerts.queue.add(alert('₹250 paid to Swiggy', _now));
    await sync.sync();
    await sync.turnOff(forget: true);
    expect(alerts.capturing, isFalse);
    expect(FinNotificationSync.isOn(prefs), isFalse);
    expect(
      (await db.select(db.finRawEventTable).get()).every((r) => r.body.isEmpty),
      isTrue,
    );
    expect(await txnCount(), 1);
  });

  group('the alerts card', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            smsGatewayProvider.overrideWithValue(FakeSms()),
            alertGatewayProvider.overrideWithValue(alerts),
            finCipherProvider.overrideWith(
              (ref) async => const PlainFinCipher(),
            ),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: const MoneySourcesScreen(),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('lists the payment apps here; asks for access, then turns on', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('money_alerts_apps')), findsOneWidget);
      expect(find.text('Google Pay'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('money_alerts_turn_on')),
      );
      await tester.tap(find.byKey(const ValueKey('money_alerts_turn_on')));
      await settle(tester);
      expect(alerts.settingsOpened, 1);
      expect(find.text('Needs notification access'), findsOneWidget);
      expect(find.byKey(const ValueKey('money_alerts_allow')), findsOneWidget);

      // The user allows it in Android settings and comes back.
      alerts.allowed = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.byKey(const ValueKey('money_alerts_check')), findsOneWidget);
      expect(find.textContaining('On'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
