import 'dart:io';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_merchants.dart';
import 'package:ascent/core/finance/fin_parser.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scenario tests: the same real-world payment, arriving any number of
/// ways, must count exactly once; and totals must be right.
void main() {
  late AppDatabase db;
  late FinEngine engine;
  var seq = 0;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    engine = FinEngine(db);
  });
  tearDown(() => db.close());

  DateTime at(int day, int h, [int m = 0]) => DateTime(2026, 12, day, h, m);

  FinRawInput sms(
    String body,
    DateTime when, {
    String sender = 'VM-HDFCBK',
    String? id,
  }) => FinRawInput(
    source: FinSource.sms,
    sourceRecordId: id ?? 'sms-${seq++}',
    sender: sender,
    body: body,
    receivedAt: when,
  );
  FinRawInput mail(String body, DateTime when, {String? id}) => FinRawInput(
    source: FinSource.email,
    sourceRecordId: id ?? 'mail-${seq++}',
    sender: 'alerts@hdfcbank.net',
    body: body,
    receivedAt: when,
  );
  FinRawInput note(
    String body,
    DateTime when, {
    String app = 'com.google.android.apps.nbu.paisa.user',
  }) => FinRawInput(
    source: FinSource.notification,
    sourceRecordId: 'n-${seq++}',
    sender: app,
    body: body,
    receivedAt: when,
  );

  Future<List<FinanceTransaction>> txns() =>
      db.select(db.financeTransactionTable).get();
  Future<int> spentInDecember() async => (await engine.summary(
    from: DateTime(2026, 12),
    to: DateTime(2027),
  )).spentMinor;

  const swiggySms =
      'Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 03/12/26\nRef 433712345678\nNot You?\nCall 18002586161';
  const swiggyMail =
      'Dear Customer, Rs.250.00 has been debited from account **1234 to VPA swiggy@icici SWIGGY on 03-12-26. '
      'Your UPI transaction reference number is 433712345678. Thank you for banking with HDFC Bank.';
  const swiggyNote = '₹250 paid to Swiggy';

  group('one payment, many messages: counted once', () {
    test('SMS and Gmail for the same UPI payment', () async {
      final a = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      final b = await engine.ingest(mail(swiggyMail, at(3, 13, 6)));
      expect(a.outcome, FinOutcome.created);
      expect(b.outcome, FinOutcome.linked);
      expect(b.transactionId, a.transactionId);
      expect(await txns(), hasLength(1));
      expect(await spentInDecember(), 25000);
    });

    test('three sources: SMS, app notification, then email', () async {
      final a = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      final b = await engine.ingest(note(swiggyNote, at(3, 13, 5)));
      final c = await engine.ingest(mail(swiggyMail, at(3, 13, 40)));
      expect(
        [a.outcome, b.outcome, c.outcome],
        [FinOutcome.created, FinOutcome.linked, FinOutcome.linked],
      );
      expect(await txns(), hasLength(1));
      final links = await (db.select(
        db.finExtractionTable,
      )..where((x) => x.transactionId.equals(a.transactionId!))).get();
      expect(links.map((l) => l.source).toSet(), {
        'sms',
        'notification',
        'email',
      }, reason: 'every source kept');
    });

    test('the notification first, then the SMS', () async {
      final a = await engine.ingest(note(swiggyNote, at(3, 13, 5)));
      // Alone, a bare notification is not sure enough to count.
      expect(a.outcome, FinOutcome.review);
      final b = await engine.ingest(sms(swiggySms, at(3, 13, 6)));
      expect(b.outcome, FinOutcome.created);
      expect(await txns(), hasLength(1));
      // The waiting alert joined the SMS payment: nothing left to check.
      expect(await engine.openReviews(), isEmpty);
    });

    test('a payment app alert first, then the bank SMS', () async {
      final a = await engine.ingest(
        note('₹250 paid to Swiggy', at(3, 13, 5), app: 'Google Pay'),
      );
      expect(a.outcome, FinOutcome.created);
      final b = await engine.ingest(sms(swiggySms, at(3, 13, 6)));
      expect(b.outcome, FinOutcome.linked);
      expect(await txns(), hasLength(1));
    });

    test(
      'money from a friend: the alert names them, the SMS has their UPI id',
      () async {
        await engine.ingest(
          note(
            '₹500 received. Rahul Sharma paid you',
            at(3, 18),
            app: 'Google Pay',
          ),
        );
        await engine.ingest(
          sms(
            'Credit Alert!\nRs.500.00 credited to HDFC Bank A/c XX1234 on 03-12-26 from VPA rahul.s@okaxis (UPI 433790001111)',
            at(3, 18, 1),
          ),
        );
        final all = await txns();
        expect(all, hasLength(1));
        expect(all.single.kind, 'income');
      },
    );

    test('a repeated SMS delivery', () async {
      await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      final again = await engine.ingest(sms(swiggySms, at(3, 13, 7)));
      expect(again.outcome, FinOutcome.duplicateMessage);
      expect(await txns(), hasLength(1));
    });

    test('the very same record fed twice is a no-op', () async {
      final input = sms(swiggySms, at(3, 13, 5), id: 'sms-42');
      await engine.ingest(input);
      final again = await engine.ingest(input);
      expect(again.outcome, FinOutcome.alreadySeen);
      expect(await db.select(db.finRawEventTable).get(), hasLength(1));
    });

    test('a duplicate Gmail thread, and one arriving a day late', () async {
      await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      final copy = await engine.ingest(mail(swiggyMail, at(3, 13, 10)));
      final thread = await engine.ingest(mail(swiggyMail, at(3, 13, 12)));
      final late = await engine.ingest(mail(swiggyMail, at(4, 9)));
      expect(copy.outcome, FinOutcome.linked);
      expect(thread.outcome, FinOutcome.duplicateMessage);
      expect(
        late.outcome,
        FinOutcome.linked,
        reason: 'same reference, within the email window',
      );
      expect(await txns(), hasLength(1));
      expect(await spentInDecember(), 25000);
    });

    test('history import, then live sync of the same messages', () async {
      final month = [
        sms(swiggySms, at(3, 13, 5), id: 'h1'),
        sms(
          'ICICI Bank Acct XX234 debited for Rs 450.00 on 03-Dec-26; ZOMATO credited. UPI:433755556666.',
          at(3, 20),
          sender: 'JD-ICICIT',
          id: 'h2',
        ),
      ];
      await engine.ingestAll(month);
      final again = await engine.ingestAll(month);
      expect(again.every((r) => r.outcome == FinOutcome.alreadySeen), isTrue);
      expect(await txns(), hasLength(2));
      expect(await spentInDecember(), 70000);
    });
  });

  group('genuine payments are never merged', () {
    test('two real ₹250 coffees on one card', () async {
      await engine.ingest(
        sms(
          'INR 250.00 spent using ICICI Bank Card XX9876 on 03-Dec-26 on STARBUCKS. Avl Limit: INR 1,47,750.00.',
          at(3, 9),
          sender: 'JD-ICICIB',
        ),
      );
      await engine.ingest(
        sms(
          'INR 250.00 spent using ICICI Bank Card XX9876 on 03-Dec-26 on STARBUCKS. Avl Limit: INR 1,47,500.00.',
          at(3, 9, 4),
          sender: 'JD-ICICIB',
        ),
      );
      expect(await txns(), hasLength(2));
      expect(await spentInDecember(), 50000);
    });

    test('same amount from two different accounts', () async {
      await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      await engine.ingest(
        sms(
          'Dear UPI user A/C X9012 debited by 250.0 on date 03Dec26 trf to SWIGGY Refno 433700009999.',
          at(3, 13, 6),
          sender: 'AD-SBIUPI',
        ),
      );
      expect(await txns(), hasLength(2));
    });

    test('a failed payment, then the retry that worked', () async {
      final failed = await engine.ingest(
        sms(
          'Your UPI transaction of Rs.250.00 to SWIGGY has failed. Amount if debited will be refunded. Ref 433799990000 -HDFC Bank',
          at(3, 13),
        ),
      );
      final ok = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      expect(failed.outcome, FinOutcome.ignored);
      expect(ok.outcome, FinOutcome.created);
      expect(await spentInDecember(), 25000);
    });
  });

  group('refunds, reversals, transfers and card bills', () {
    test('refund, then another purchase of the same amount', () async {
      const buy =
          'Spent Rs.1,299 On HDFC Bank Card 5678 At AMAZON PAY INDIA On 2026-12-03:14:22:10.';
      final first = await engine.ingest(sms(buy, at(3, 14, 23)));
      final refund = await engine.ingest(
        sms(
          'Rs.1,299.00 refunded to your HDFC Bank Card 5678 by AMAZON PAY INDIA on 05-12-26.',
          at(5, 10),
        ),
      );
      final second = await engine.ingest(
        sms(
          'Spent Rs.1,299 On HDFC Bank Card 5678 At AMAZON PAY INDIA On 2026-12-06:11:02:44.',
          at(6, 11, 3),
        ),
      );
      expect([
        first.outcome,
        refund.outcome,
        second.outcome,
      ], everyElement(FinOutcome.created));
      final rows = {for (final t in await txns()) t.id: t};
      expect(rows[refund.transactionId]!.kind, 'refund');
      expect(
        rows[refund.transactionId]!.relatedTransactionId,
        first.transactionId,
      );
      final s = await engine.summary(
        from: DateTime(2026, 12),
        to: DateTime(2027),
      );
      expect(s.spentMinor, 129900);
      expect(s.refundedMinor, 129900);
      expect(s.incomeMinor, 0, reason: 'a refund is not income');
    });

    test('a reversed UPI payment cancels it out', () async {
      final buy = await engine.ingest(
        sms(
          'ICICI Bank Acct XX234 debited for Rs 450.00 on 03-Dec-26; ZOMATO credited. UPI:433755556666.',
          at(3, 20),
          sender: 'JD-ICICIT',
        ),
      );
      final back = await engine.ingest(
        sms(
          'Rs 450.00 reversed to your ICICI Bank Acct XX234 on 04-Dec-26 for UPI txn 433755556666.',
          at(4, 8),
          sender: 'JD-ICICIT',
        ),
      );
      final rows = {for (final t in await txns()) t.id: t};
      expect(rows[back.transactionId]!.relatedTransactionId, buy.transactionId);
      expect(await spentInDecember(), 0);
    });

    test(
      'moving money between own accounts is neither spending nor income',
      () async {
        await engine.ingest(
          sms(
            'Rs.10,000.00 debited from A/c XX1234 on 03-12-26 to VPA arun@oksbi. Ref 433700000001 -HDFC Bank',
            at(3, 18),
          ),
        );
        await engine.ingest(
          sms(
            'Dear SBI UPI User, ur A/cX9012 credited by Rs10000 on 03Dec26 by  (Ref no 433700000001)',
            at(3, 18, 2),
            sender: 'AD-SBIUPI',
          ),
        );
        final s = await engine.summary(
          from: DateTime(2026, 12),
          to: DateTime(2027),
        );
        expect(s.spentMinor, 0);
        expect(s.incomeMinor, 0);
        expect(s.movedMinor, 2000000);
        expect((await txns()).map((t) => t.kind).toSet(), {'transfer'});
      },
    );

    test('paying the card bill is not spending again', () async {
      await engine.ingest(
        sms(
          'INR 2,450.00 spent using ICICI Bank Card XX9876 on 03-Dec-26 on FLIPKART. Avl Limit: INR 1,47,550.00.',
          at(3, 12),
          sender: 'JD-ICICIB',
        ),
      );
      await engine.ingest(
        sms(
          'Rs.15,000.00 debited from A/c XX1234 on 05-12-26 to CRED CLUB credit card bill. Ref 433744445555 -HDFC Bank',
          at(5, 9),
        ),
      );
      await engine.ingest(
        sms(
          'Payment of Rs 15,000.00 received towards your ICICI Bank Credit Card XX9876 on 05-Dec-26. Thank you.',
          at(5, 9, 3),
          sender: 'JD-ICICIB',
        ),
      );
      final s = await engine.summary(
        from: DateTime(2026, 12),
        to: DateTime(2027),
      );
      expect(s.spentMinor, 245000);
      expect(s.incomeMinor, 0);
    });

    test('currencies are never added together', () async {
      await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      await engine.ingest(
        sms(
          'USD 12.99 spent using ICICI Bank Card XX9876 on 04-Dec-26 on SPOTIFY. Avl Limit: INR 1,40,000.00.',
          at(4, 7),
          sender: 'JD-ICICIB',
        ),
      );
      expect(await spentInDecember(), 25000);
      final usd = await engine.summary(
        from: DateTime(2026, 12),
        to: DateTime(2027),
        currency: 'USD',
      );
      expect(usd.spentMinor, 1299);
    });
  });

  group('the user stays in charge', () {
    test('something typed by hand is never merged without asking', () async {
      await db.financeDao.insertTransaction(
        FinanceTransactionTableCompanion.insert(
          title: 'Lunch',
          amount: 250,
          date: at(3, 13),
          category: const Value('Food & Groceries'),
        ),
      );
      final r = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      expect(r.outcome, FinOutcome.review);
      final review = (await engine.openReviews()).single;
      expect(review.reason, 'possibleDuplicate');
      await engine.mergeReview(review.id);
      expect(await txns(), hasLength(1));
      expect(await engine.openReviews(), isEmpty);
      expect(await spentInDecember(), 25000);
    });

    test('Confirm in review records it as new', () async {
      await db.financeDao.insertTransaction(
        FinanceTransactionTableCompanion.insert(
          title: 'Lunch',
          amount: 250,
          date: at(3, 13),
        ),
      );
      await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      await engine.confirmReview((await engine.openReviews()).single.id);
      expect(await txns(), hasLength(2));
    });

    test('a category correction sticks and teaches the merchant', () async {
      final a = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      expect((await txns()).single.category, FinCategory.food);
      await engine.setCategory(a.transactionId!, FinCategory.groceries);
      // Another source for the same payment never undoes the edit.
      await engine.ingest(mail(swiggyMail, at(3, 13, 20)));
      expect((await txns()).single.category, FinCategory.groceries);
      // The next Swiggy payment follows the correction.
      await engine.ingest(
        sms(
          'Sent Rs.180.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 04/12/26\nRef 433712349999',
          at(4, 20),
        ),
      );
      expect((await txns()).map((t) => t.category).toSet(), {
        FinCategory.groceries,
      });
    });

    test(
      'an edit through the old Money sheet keeps the engine fields',
      () async {
        final a = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
        final before = (await txns()).single;
        await db.financeDao.updateTransaction(
          FinanceTransactionTableCompanion(
            id: Value(a.transactionId!),
            title: const Value('Dinner'),
            amount: const Value(300),
          ),
        );
        final after = (await txns()).single;
        expect(after.title, 'Dinner');
        expect(after.amountMinor, 30000);
        expect(after.uuid, before.uuid);
        expect(after.refId, '433712345678');
        expect(after.userEdited, isTrue);
      },
    );

    test('a deleted transaction is not found again', () async {
      final a = await engine.ingest(sms(swiggySms, at(3, 13, 5)));
      await db.financeDao.deleteTransaction(a.transactionId!);
      await engine.ingest(mail(swiggyMail, at(3, 14)));
      expect(await txns(), isEmpty);
    });
  });

  group('robust', () {
    test('a crash while processing is kept and retried', () async {
      final broken = FinEngine(db, parser: _Exploding());
      final r = await broken.ingest(sms(swiggySms, at(3, 13, 5)));
      expect(r.outcome, FinOutcome.failed);
      final raw = (await db.select(db.finRawEventTable).get()).single;
      expect(raw.status, 'failed');
      expect(raw.attempts, 1);
      expect(await engine.retryFailed(), 1);
      expect(await txns(), hasLength(1));
    });

    test('OTPs, offers and requests leave no trace in the totals', () async {
      await engine.ingest(
        sms(
          '123456 is your OTP for txn of Rs.2,450.00 at FLIPKART on HDFC Bank Card 5678. Do not share it.',
          at(3, 9),
        ),
      );
      await engine.ingest(
        sms(
          'rahul.s@okaxis has requested Rs 300 from you on Kotak UPI. Approve the request in the app.',
          at(3, 9),
          sender: 'VK-KOTAKB',
        ),
      );
      expect(await txns(), isEmpty);
      expect(
        (await db.select(db.finRawEventTable).get())
            .map((r) => r.status)
            .toSet(),
        {'ignored'},
      );
    });

    test('a busy month adds up exactly', () async {
      // 60 coffees, salary, rent, a refund, a transfer, a card bill.
      for (var i = 0; i < 60; i++) {
        final d = 1 + i % 28;
        await engine.ingest(
          sms(
            'INR 180.50 spent using ICICI Bank Card XX9876 on ${d.toString().padLeft(2, '0')}-Dec-26 on STARBUCKS. Avl Limit: INR ${100000 - i}.00.',
            at(d, 8, i % 60),
            sender: 'JD-ICICIB',
          ),
        );
      }
      await engine.ingest(
        sms(
          'Rs.85,000.00 credited to A/c XX1234 on 01-12-26 by NEFT-SALARY ACME TECH PVT LTD.',
          at(1, 10),
        ),
      );
      await engine.ingest(
        sms(
          'Rs.20,000.00 debited from A/c XX1234 on 02-12-26 to VPA landlord@okhdfcbank. Ref 433700000777',
          at(2, 10),
        ),
      );
      await engine.ingest(
        sms(
          'Rs.180.50 refunded to your ICICI Bank Card 9876 by STARBUCKS on 10-12-26.',
          at(10, 12),
          sender: 'JD-ICICIB',
        ),
      );
      await engine.ingest(
        sms(
          'Rs.15,000.00 debited from A/c XX1234 on 05-12-26 to CRED CLUB credit card bill. Ref 433744445555',
          at(5, 9),
        ),
      );
      final s = await engine.summary(
        from: DateTime(2026, 12),
        to: DateTime(2027),
      );
      expect(s.spentMinor, 60 * 18050 + 2000000 - 18050);
      expect(s.incomeMinor, 8500000);
      expect(s.netMinor, 8500000 - (60 * 18050 + 2000000 - 18050));
      expect(s.byCategory[FinCategory.food], 59 * 18050);
    });
  });

  test(
    'the migration from version 32 fills older rows and keeps every amount',
    () async {
      final dir = await Directory.systemTemp.createTemp('fin_migrate');
      final file = File('${dir.path}/db.sqlite');
      var old = AppDatabase.forTesting(NativeDatabase(file));
      await old.customStatement(
        "INSERT INTO finance_transactions (title, amount, type, category, date, account, is_recurring, created_at) VALUES ('Groceries', 432.1, 'expense', 'Food & Groceries', 1764700000, 'UPI', 0, 1764700000)",
      );
      await old.customStatement(
        "INSERT INTO finance_transactions (title, amount, type, category, date, account, is_recurring, created_at) VALUES ('Salary', 85000, 'income', 'Other', 1764700000, 'Bank Account', 0, 1764700000)",
      );
      // Turn it back into a version 32 database.
      // Its history triggers came later and name the newer columns.
      final triggers = await old
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'trigger' "
            "AND name LIKE 'history_finance_transactions%'",
          )
          .get();
      for (final t in triggers) {
        await old.customStatement('DROP TRIGGER ${t.read<String>('name')}');
      }
      for (final c in [
        'uuid',
        'amount_minor',
        'currency',
        'kind',
        'merchant_key',
        'account_last4',
        'ref_id',
        'origin',
        'user_edited',
        'related_transaction_id',
        'updated_at',
        'deleted_at',
      ]) {
        await old.customStatement(
          'ALTER TABLE finance_transactions DROP COLUMN $c',
        );
      }
      for (final t in [
        'fin_raw_events',
        'fin_extractions',
        'fin_merchants',
        'fin_accounts',
        'fin_reviews',
        'fin_audit_log',
        'fin_sources',
      ]) {
        await old.customStatement('DROP TABLE $t');
      }
      await old.customStatement('PRAGMA user_version = 32');
      await old.close();

      final db2 = AppDatabase.forTesting(NativeDatabase(file));
      final rows = await db2.select(db2.financeTransactionTable).get();
      expect(rows.map((r) => r.amountMinor), [43210, 8500000]);
      expect(rows.map((r) => r.kind), ['purchase', 'income']);
    expect(rows.first.category, 'Food & Dining', reason: 'old names are converted');
      expect(rows.every((r) => r.uuid != null && r.uuid!.length == 32), isTrue);
      expect(
        rows.every((r) => r.origin == 'manual' && r.currency == 'INR'),
        isTrue,
      );
      // And the engine works on the migrated database.
      final r = await FinEngine(db2).ingest(
        FinRawInput(
          source: FinSource.sms,
          sourceRecordId: 'x',
          sender: 'VM-HDFCBK',
          body: swiggySms,
          receivedAt: DateTime(2026, 12, 3, 13, 5),
        ),
      );
      expect(r.outcome, FinOutcome.created);
      await db2.close();
      await dir.delete(recursive: true);
    },
  );
}

class _Exploding extends FinParser {
  @override
  FinParsed? parse({
    required String body,
    required DateTime receivedAt,
    String sender = '',
  }) => throw StateError('boom');
}
