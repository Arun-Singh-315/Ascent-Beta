import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/contacts/phone_contacts.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/today/call_flow.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakePhone extends PhoneContacts {
  _FakePhone({this.allowed = true});
  bool allowed;
  final calls = <String>[];
  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> request() async => allowed = true;
  @override
  Future<List<PhoneContact>> search(String name, {int limit = 6}) async =>
      contactSearchWords(name).contains('mummy')
      ? const [(name: 'Mummy', phone: '+91 98765 43210')]
      : const [];
  @override
  Future<PhoneContact?> pick() async => (name: 'Ravi', phone: '99999');
  @override
  Future<String> call(String phone) async {
    calls.add(phone);
    return 'called';
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  test('reads who to call from the to-do', () {
    expect(callTarget('Call mom at 6'), 'mom');
    expect(callTarget('call Rahul Sharma tomorrow'), 'Rahul Sharma');
    expect(callTarget('Phone dad'), 'dad');
    expect(callTarget('ring didi tonight'), 'didi');
    expect(callTarget('Buy milk'), isNull);
    expect(callTarget('Recall the plan'), isNull);
    expect(contactSearchWords('Mom'), contains('mummy'));
  });

  test('the contact goes with the to-do and comes back on Undo', () async {
    final id = await db.taskDao.insertTask(
      TaskTableCompanion.insert(title: 'Call mom'),
    );
    await db.taskDao.setContact(id, 'Mummy', '+91 98765 43210');
    expect((await db.taskDao.contactFor(id))?.name, 'Mummy');
    await db.taskDao.setContact(id, 'Maa', '111');
    expect((await db.taskDao.contactFor(id))?.phone, '111');
    await db.taskDao.deleteTask(id);
    expect(await db.taskDao.contactFor(id), isNull);
    expect(await db.taskDao.restoreDeletedTask(id), isTrue);
    expect((await db.taskDao.contactFor(id))?.name, 'Maa');
  });

  Future<(_FakePhone, int)> pump(WidgetTester t, {bool allowed = true}) async {
    final phone = _FakePhone(allowed: allowed);
    final id = (await t.runAsync(
      () => db.taskDao.insertTask(TaskTableCompanion.insert(title: 'Call mom')),
    ))!;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          phoneContactsProvider.overrideWithValue(phone),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (c, ref, _) => TextButton(
                onPressed: () =>
                    callForTask(c, ref, taskId: id, title: 'Call mom at 6'),
                child: const Text('call'),
              ),
            ),
          ),
        ),
      ),
    );
    return (phone, id);
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('first tap: pick Mummy from contacts, saved, then calls', (
    t,
  ) async {
    final (phone, id) = await pump(t);
    await t.tap(find.text('call'));
    await settle(t);
    expect(find.text('Who is Mom?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('call_match_+91 98765 43210')));
    await settle(t);
    expect(phone.calls, ['+91 98765 43210']);
    final saved = await t.runAsync(() => db.taskDao.contactFor(id));
    expect(saved?.name, 'Mummy');
    // Next tap calls straight away, no sheet.
    await t.tap(find.text('call'));
    await settle(t);
    expect(find.text('Who is Mom?'), findsNothing);
    expect(phone.calls, hasLength(2));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('contacts off: one button to allow, then the match shows', (
    t,
  ) async {
    final (phone, _) = await pump(t, allowed: false);
    await t.tap(find.text('call'));
    await settle(t);
    expect(find.byKey(const ValueKey('call_allow_contacts')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('call_allow_contacts')));
    await settle(t);
    expect(
      find.byKey(const ValueKey('call_match_+91 98765 43210')),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('call_pick_contact')));
    await settle(t);
    expect(phone.calls, ['99999']);
    await t.pumpWidget(const SizedBox());
  });
}
