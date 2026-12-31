import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/database/app_database.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/finance/fin_types.dart';
import '../../core/finance/scheduled_payment.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/radar/radar_parser.dart';
import 'money_data.dart';
import 'money_more_screens.dart' show allTxnsProvider;
import 'money_tips.dart';

/// What a payment leaving soon is.
enum LeaveKind { failed, subscription, sip, emi, card, bill }

/// One payment that will leave your account soon: found in your own
/// payments (it repeats) or in a bank message (an autopay notice, a card
/// statement, an EMI, a bill), or both, but always one line per payee.
@immutable
class Leaving {
  const Leaving({
    required this.key,
    required this.name,
    required this.on,
    required this.kind,
    this.amountMinor,
    this.everyDays,
    this.fromSms = false,
    this.wasMinor,
  });

  /// The payee, as one key ("netflix"), so the same thing never shows twice.
  final String key;
  final String name;
  final DateTime on;
  final LeaveKind kind;
  final int? amountMinor;

  /// 7, 30, 90 or 365 when it repeats.
  final int? everyDays;

  /// A bank message said so (not only a guess from past payments).
  final bool fromSms;

  /// What it was before, when the new amount is higher.
  final int? wasMinor;

  /// "netflix|2026-12-21": this payment on this day, for Paid and Skip.
  String get id => '$key|${DateFormat('yyyy-MM-dd').format(on)}';

  Leaving copyWith({
    DateTime? on,
    int? amountMinor,
    bool? fromSms,
    int? wasMinor,
    LeaveKind? kind,
  }) => Leaving(
    key: key,
    name: name,
    on: on ?? this.on,
    kind: kind ?? this.kind,
    amountMinor: amountMinor ?? this.amountMinor,
    everyDays: everyDays,
    fromSms: fromSms ?? this.fromSms,
    wasMinor: wasMinor ?? this.wasMinor,
  );
}

LeaveKind _kindOf(PaymentKind k) => switch (k) {
  PaymentKind.sip => LeaveKind.sip,
  PaymentKind.subscription => LeaveKind.subscription,
  PaymentKind.bill => LeaveKind.bill,
};

final _sip = RegExp(
  r'\b(sip|mutual\s*fund|groww|zerodha|kuvera|etmoney|nps|ppf)\b',
  caseSensitive: false,
);

String _keyOf(String name) {
  final k = merchantKey(name);
  return k.isEmpty ? name.trim().toLowerCase() : k;
}

int _days(RadarCycle c) => switch (c) {
  RadarCycle.weekly => 7,
  RadarCycle.monthly => 30,
  RadarCycle.quarterly => 90,
  RadarCycle.yearly => 365,
};

/// Everything leaving in the next [within] days, failed payments first,
/// then by date.
///
/// [txns] are your payments of the past year; [signals] what bank messages
/// said, with when each arrived. A bank message wins over a guess for the
/// same payee (its date and amount are the bank's own). Something already
/// paid, or that you marked paid or skipped ([done], by [Leaving.id]), is
/// left out, and so is anything you stopped ([stopped], the payee and the
/// day you stopped it) until it is paid again.
List<Leaving> leavingSoon({
  required List<FinanceTransaction> txns,
  List<(RadarSignal, DateTime)> signals = const [],
  required DateTime now,
  Set<String> done = const {},
  Map<String, DateTime> stopped = const {},
  int within = 30,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final last = today.add(Duration(days: within));
  final byKey = <String, Leaving>{};

  String keyOfTxn(FinanceTransaction t) => t.merchantKey ?? _keyOf(t.title);
  bool paidSince(String key, DateTime from) => txns.any(
    (t) => t.deletedAt == null && keyOfTxn(t) == key && !t.date.isBefore(from),
  );

  // 1. What repeats in your own payments.
  for (final r in detectRecurring(txns, now)) {
    var on = DateTime(r.next.year, r.next.month, r.next.day);
    while (on.isBefore(today)) {
      on = on.add(Duration(days: r.everyDays));
    }
    if (on.isAfter(last)) continue;
    final key = r.latest.merchantKey ?? _keyOf(r.title);
    byKey[key] = Leaving(
      key: key,
      name: r.title,
      on: on,
      kind: _kindOf(paymentKind(r)),
      amountMinor: r.amountMinor,
      everyDays: r.everyDays,
    );
  }

  // 2. What the bank said is coming, oldest message first so the newest wins.
  final told = [...signals]..sort((a, b) => a.$2.compareTo(b.$2));
  for (final (s, at) in told) {
    final key = _keyOf(s.merchant);
    if (s.kind == RadarKind.failedPayment) {
      if (now.difference(at).inDays > 3 || paidSince(key, at)) continue;
      byKey[key] = Leaving(
        key: key,
        name: s.merchant,
        on: DateTime(at.year, at.month, at.day),
        kind: LeaveKind.failed,
        amountMinor: s.amountMinor,
      );
      continue;
    }
    var due = s.dueDate;
    if (due == null) continue;
    if (s.cycle != null) due = nextDue(due, s.cycle!, today);
    due = DateTime(due.year, due.month, due.day);
    if (due.isBefore(today) || due.isAfter(last)) continue;
    // Paid already: a payment to them since a few days before it was due.
    if (paidSince(key, due.subtract(const Duration(days: 3)))) continue;
    final kind = switch (s.kind) {
      RadarKind.cardStatement => LeaveKind.card,
      RadarKind.emi => LeaveKind.emi,
      RadarKind.bill => LeaveKind.bill,
      _ => _sip.hasMatch(s.merchant) ? LeaveKind.sip : LeaveKind.subscription,
    };
    final had = byKey[key];
    if (had != null && had.kind == LeaveKind.failed) continue;
    final up =
        had?.amountMinor != null &&
            s.amountMinor != null &&
            s.amountMinor! > had!.amountMinor! * 1.05
        ? had.amountMinor
        : null;
    byKey[key] = Leaving(
      key: key,
      name: had?.name ?? s.merchant,
      on: due,
      kind: had?.kind == LeaveKind.sip ? LeaveKind.sip : kind,
      amountMinor: s.amountMinor ?? had?.amountMinor,
      everyDays: s.cycle == null ? had?.everyDays : _days(s.cycle!),
      fromSms: true,
      wasMinor: up,
    );
  }

  return [
    for (final l in byKey.values)
      if (!done.contains(l.id) &&
          !(stopped[l.key] != null && !paidSince(l.key, stopped[l.key]!)))
        l,
  ]..sort((a, b) {
    if ((a.kind == LeaveKind.failed) != (b.kind == LeaveKind.failed)) {
      return a.kind == LeaveKind.failed ? -1 : 1;
    }
    return a.on.compareTo(b.on);
  });
}

/// "Today", "Tomorrow", "In 5 days, Thu 25 Dec", or "Failed" for a payment
/// that did not go through.
String leavingWhen(Leaving l, DateTime now) {
  if (l.kind == LeaveKind.failed) return 'Didn’t go through';
  final d = l.on.difference(DateTime(now.year, now.month, now.day)).inDays;
  return switch (d) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => 'In $d days, ${DateFormat('EEE d MMM').format(l.on)}',
  };
}

/// What it is, in a word or two: "renews", "SIP", "EMI", "card bill".
String leavingWhat(Leaving l) => switch (l.kind) {
  LeaveKind.failed => 'pay again so it doesn’t lapse',
  LeaveKind.subscription => 'renews',
  LeaveKind.sip => 'SIP',
  LeaveKind.emi => 'EMI',
  LeaveKind.card => 'card bill',
  LeaveKind.bill => 'bill',
};

/// What bank messages of the last four months say is coming up. Read on the
/// phone from the messages Money keeps; nothing is sent anywhere.
final leavingSignalsProvider =
    FutureProvider.autoDispose<List<(RadarSignal, DateTime)>>((ref) async {
      final db = ref.watch(databaseProvider);
      final cipher = await ref.watch(finCipherProvider.future);
      final since = DateTime.now().subtract(const Duration(days: 120));
      final rows =
          await (db.select(db.finRawEventTable)..where(
                (r) =>
                    r.status.equals('ignored') &
                    r.deletedAt.isNull() &
                    r.body.equals('').not() &
                    r.source.equals(FinSource.receipt.name).not() &
                    r.receivedAt.isBiggerThanValue(since),
              ))
              .get();
      final out = <(RadarSignal, DateTime)>[];
      for (final r in rows) {
        try {
          final s = parseRadar(
            body: cipher.open(r.body),
            sender: r.sender,
            receivedAt: r.receivedAt,
          );
          if (s != null) out.add((s, r.receivedAt));
        } catch (_) {
          // A message that can't be read is skipped.
        }
      }
      return out;
    });

const _doneKey = 'money_leaving_done';
const _stoppedKey = 'money_leaving_stopped';

/// Your answers: payments marked paid or skipped, and payees you stopped.
@immutable
class LeavingChoices {
  const LeavingChoices(this.done, this.stopped);
  final Set<String> done;
  final Map<String, DateTime> stopped;
}

class LeavingChoicesNotifier extends Notifier<LeavingChoices> {
  @override
  LeavingChoices build() {
    final p = ref.watch(sharedPreferencesProvider);
    final stopped = <String, DateTime>{};
    for (final x in p.getStringList(_stoppedKey) ?? const <String>[]) {
      final i = x.lastIndexOf('|');
      final d = i > 0 ? DateTime.tryParse(x.substring(i + 1)) : null;
      if (d != null) stopped[x.substring(0, i)] = d;
    }
    return LeavingChoices({...?p.getStringList(_doneKey)}, stopped);
  }

  Future<void> _save(LeavingChoices c) async {
    state = c;
    final p = ref.read(sharedPreferencesProvider);
    // Keep the last 200 answers; older ones are long past.
    final done = c.done.toList();
    await p.setStringList(
      _doneKey,
      done.length > 200 ? done.sublist(done.length - 200) : done,
    );
    await p.setStringList(_stoppedKey, [
      for (final e in c.stopped.entries)
        '${e.key}|${e.value.toIso8601String()}',
    ]);
  }

  Future<void> markDone(Leaving l) =>
      _save(LeavingChoices({...state.done, l.id}, state.stopped));

  Future<void> stop(Leaving l) => _save(
    LeavingChoices(state.done, {...state.stopped, l.key: DateTime.now()}),
  );

  Future<void> restore(LeavingChoices c) => _save(c);
}

final leavingChoicesProvider =
    NotifierProvider<LeavingChoicesNotifier, LeavingChoices>(
      LeavingChoicesNotifier.new,
    );

/// What leaves in the next 30 days, worked out from your scheduled SIPs /
/// credit cards / pay-someone commitments, the past year's payments, the
/// bank's messages and your choices. Home's Money panel shows the first of it.
final leavingNowProvider = Provider.autoDispose<List<Leaving>>((ref) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final last = today.add(const Duration(days: 30));
  final since = now.subtract(const Duration(days: 400));
  final c = ref.watch(leavingChoicesProvider);
  final detected = leavingSoon(
    txns: [
      for (final x in ref.watch(allTxnsProvider).value ?? const [])
        if (x.date.isAfter(since)) x,
    ],
    signals: ref.watch(leavingSignalsProvider).value ?? const [],
    now: now,
    done: c.done,
    stopped: c.stopped,
  );
  final manual = ref.watch(scheduledPaymentsProvider);
  final merged = <Leaving>[];
  final seenKeys = <String>{};
  for (final s in manual) {
    if (s.settled) continue;
    if (s.dueDay.isAfter(last)) continue;
    final k = _keyOf(s.title);
    seenKeys.add(k);
    merged.add(
      Leaving(
        key: 'sched:${s.id}',
        name: s.title,
        on: s.dueDay,
        kind: switch (s.kind) {
          ScheduledPaymentKind.sip => LeaveKind.sip,
          ScheduledPaymentKind.creditCard => LeaveKind.card,
          ScheduledPaymentKind.emi => LeaveKind.emi,
          ScheduledPaymentKind.bill ||
          ScheduledPaymentKind.paySomeone => LeaveKind.bill,
        },
        amountMinor: s.amountMinor > 0 ? s.amountMinor : null,
        everyDays: switch (s.repeat) {
          ScheduledRepeat.monthly => 30,
          ScheduledRepeat.quarterly => 90,
          ScheduledRepeat.yearly => 365,
          ScheduledRepeat.once => null,
        },
      ),
    );
  }
  for (final d in detected) {
    if (seenKeys.contains(_keyOf(d.name))) continue;
    merged.add(d);
  }
  merged.sort((a, b) {
    if (a.kind == LeaveKind.failed && b.kind != LeaveKind.failed) return -1;
    if (b.kind == LeaveKind.failed && a.kind != LeaveKind.failed) return 1;
    return a.on.compareTo(b.on);
  });
  return merged;
});
