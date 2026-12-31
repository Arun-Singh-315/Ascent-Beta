import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../finance/fin_merchants.dart';
import 'travel_service.dart';
import 'travel_split.dart';
import 'trip_share.dart';

/// One person's part of one bill.
class BillLine {
  const BillLine(this.bill, this.part);
  final TripExpenseRow bill;
  final double part;
}

/// What one person owes or gets on a trip, and why.
class PersonBill {
  const PersonBill({
    required this.who,
    required this.lines,
    required this.share,
    required this.paid,
    required this.given,
    required this.got,
    required this.todo,
  });
  final TripPersonRow who;

  /// The bills they share, oldest first.
  final List<BillLine> lines;

  /// Their part of the spending, and what they paid towards it.
  final double share, paid;

  /// Pay-backs already sent and received.
  final double given, got;

  /// What still has to move to or from them.
  final List<Settlement> todo;

  bool owes(Settlement s) => s.from == who.id;
}

/// Whether only [person] shares [e]: their own coffee, nobody's business.
bool onlyFor(TripView t, TripExpenseRow e, String? person) {
  final s = t.shares.where((x) => x.expenseId == e.id).toList();
  return s.length == 1 && s.single.personId == person && e.paidBy == person;
}

PersonBill personBill(TripView t, String person) {
  final lines = [
    for (final e in t.expenses)
      if (e.kind == 'expense')
        for (final s in t.shares)
          if (s.expenseId == e.id && s.personId == person && s.amount > 0)
            BillLine(e, s.amount),
  ]..sort((a, b) => a.bill.at.compareTo(b.bill.at));
  double sum(Iterable<double> x) => x.fold(0, (a, b) => a + b);
  final back = t.expenses.where((e) => e.kind != 'expense').toList();
  return PersonBill(
    who: t.people.firstWhere((p) => p.id == person),
    lines: lines,
    share: t.shareOf(person),
    paid: t.paidBy(person),
    given: sum(back.where((e) => e.paidBy == person).map((e) => e.amount)),
    got: sum([
      for (final e in back)
        for (final s in t.shares)
          if (s.expenseId == e.id && s.personId == person) s.amount,
    ]),
    todo: [
      for (final s in t.settlements)
        if (s.from == person || s.to == person) s,
    ],
  );
}

String inr(double v) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
).format(v.round());

/// A UPI address as people write them: name@bank.
final upiShape = RegExp(r'^[\w.\-]{2,}@[A-Za-z][A-Za-z0-9.\-]{1,}$');

/// A UPI payment, the same line whether it is opened or scanned. Whole
/// rupees, the way the bill shows it.
String upiLink({
  required String to,
  required String name,
  required double amount,
  required String note,
}) {
  String q(String v) => Uri.encodeComponent(v);
  final short = note.length > 40 ? note.substring(0, 40) : note;
  return 'upi://pay?pa=${to.trim()}&pn=${q(name)}'
      '&am=${amount.round()}.00&cu=INR&tn=${q(short)}';
}

final _d = DateFormat('d MMM');
String? _dates(TripView t) {
  final a = t.trip.startDay, b = t.trip.endDay;
  if (a == null) return null;
  final sameDay =
      b == null ||
      (a.year == b.year && a.month == b.month && a.day == b.day);
  return sameDay ? _d.format(a) : '${_d.format(a)} to ${_d.format(b)}';
}

/// The bill as a message one friend gets. [whole] adds every expense of the
/// trip, not just theirs. My own private costs are never in it.
String billText(
  TripView t,
  PersonBill b, {
  required String me,
  String? upi,
  bool whole = false,
}) {
  String name(String id) => id == t.me?.id ? me : t.nameOf(id);
  return [
    'Hi ${b.who.name}, your part of *${t.trip.name}*${_dates(t) == null ? '' : ' (${_dates(t)})'}',
    '',
    if (b.todo.isEmpty) '*All even, nothing to pay.*',
    for (final s in b.todo)
      b.owes(s)
          ? '*Please pay ${name(s.to)} ${inr(s.amount)}*'
          : '*You get ${inr(s.amount)} from ${name(s.from)}*',
    if (upi != null && b.todo.any((s) => b.owes(s) && s.to == t.me?.id))
      'UPI: $upi',
    '',
    for (final l in b.lines) '${l.bill.title}: ${inr(l.part)}',
    'Your share: ${inr(b.share)}',
    if (b.paid > 0) 'You already paid: ${inr(b.paid)}',
    if (b.given > 0) 'Paid back: ${inr(b.given)}',
    if (b.got > 0) 'Got back: ${inr(b.got)}',
    if (whole) ...[
      '',
      '*Every expense*',
      for (final e in _shared(t))
        '${_d.format(e.at)}  ${e.title}: ${inr(e.amount)}, ${e.paidBy == null ? 'someone' : name(e.paidBy!)} paid',
      'Together: ${inr(_shared(t).fold(0, (a, e) => a + e.amount))}',
    ],
  ].join('\n');
}

List<TripExpenseRow> _shared(TripView t) => [
  for (final e in t.expenses)
    if (e.kind == 'expense' && !onlyFor(t, e, e.paidBy)) e,
]..sort((a, b) => a.at.compareTo(b.at));

/// The same bill as a PDF. [qr] is a picture of the payment code.
List<PdfBlock> billPdf(
  TripView t,
  PersonBill b, {
  required String me,
  String? qr,
  bool whole = false,
}) {
  String name(String id) => id == t.me?.id ? me : t.nameOf(id);
  return [
    pdfTitle('${b.who.name}’s bill'),
    pdfText([t.trip.name, ?_dates(t)].join(', ')),
    for (final s in b.todo)
      pdfRow(
        b.owes(s) ? 'Please pay ${name(s.to)}' : 'You get from ${name(s.from)}',
        end: inr(s.amount),
        strong: true,
      ),
    if (b.todo.isEmpty) pdfRow('All even, nothing to pay', strong: true),
    if (qr != null) ...[
      pdfSquare(qr),
      pdfText('Scan to pay $me with any UPI app'),
    ],
    pdfHead('What it’s made of'),
    for (final l in b.lines)
      pdfRow(
        l.bill.title,
        sub: '${_d.format(l.bill.at)}, ${inr(l.bill.amount)} in all',
        end: inr(l.part),
      ),
    pdfRow('Your share', end: inr(b.share), strong: true),
    if (b.paid > 0) pdfRow('Already paid', end: inr(b.paid)),
    if (b.given > 0) pdfRow('Paid back', end: inr(b.given)),
    if (b.got > 0) pdfRow('Got back', end: inr(b.got)),
    if (whole) ...[
      pdfHead('Every expense of the trip'),
      for (final e in _shared(t))
        pdfRow(
          e.title,
          sub:
              '${_d.format(e.at)}, ${e.paidBy == null ? 'someone' : name(e.paidBy!)} paid',
          end: inr(e.amount),
        ),
    ],
  ];
}

/// Payments Money saw during the trip that no bill covers yet, newest first.
/// [hidden] were said to be something else.
///
/// Only what looks like trip spending is offered: never a subscription, a
/// bill, rent, an investment or a repeating payment, and never a shop you
/// already paid twice in the 90 days before the trip (your home regulars,
/// such as the grocer or Netflix).
const _notTrip = {
  FinCategory.subscriptions,
  FinCategory.bills,
  FinCategory.rent,
  FinCategory.investments,
  FinCategory.transfers,
  FinCategory.education,
  FinCategory.income,
  FinCategory.refunds,
};

List<FinanceTransaction> unbilled(
  TripView t,
  List<FinanceTransaction> seen, {
  Set<int> hidden = const {},
}) {
  final a = t.trip.startDay, b = t.trip.endDay;
  if (a == null) return const [];
  final from = DateTime(a.year, a.month, a.day);
  final to = b == null ? null : DateTime(b.year, b.month, b.day + 1);
  final mine = [
    for (final e in t.expenses)
      if (e.paidBy == t.me?.id) e,
  ];
  final taken = {for (final e in t.expenses) ?e.moneyId};
  String who(FinanceTransaction x) =>
      (x.merchantKey ?? x.title).trim().toLowerCase();
  final before = from.subtract(const Duration(days: 90));
  final count = <String, int>{};
  for (final x in seen) {
    if (x.deletedAt == null &&
        x.date.isBefore(from) &&
        x.date.isAfter(before)) {
      count.update(who(x), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return [
    for (final x in seen)
      if (x.deletedAt == null &&
          (x.kind == 'purchase' || (x.kind == null && x.type == 'expense')) &&
          !x.date.isBefore(from) &&
          (to == null || x.date.isBefore(to)) &&
          !taken.contains(x.id) &&
          !hidden.contains(x.id) &&
          !x.isRecurring &&
          !_notTrip.contains(x.category) &&
          (count[who(x)] ?? 0) < 2 &&
          // Typed in by hand already: the same sum within a day.
          !mine.any(
            (e) =>
                (e.amount - x.amount).abs() < 1 &&
                e.at.difference(x.date).inHours.abs() < 24,
          ))
        x,
  ]..sort((a, b) => b.date.compareTo(a.date));
}

/// The four kinds the own-cost bar shows.
enum CostKind {
  travel('Travel'),
  stay('Stay'),
  food('Food'),
  rest('The rest');

  const CostKind(this.label);
  final String label;

  static CostKind of(String? category) => switch (BillCategory.from(category)) {
    BillCategory.transport => travel,
    BillCategory.stay => stay,
    BillCategory.food || BillCategory.drinks => food,
    _ => rest,
  };
}

/// My own cost by kind: my share, not what I paid out.
Map<CostKind, double> ownCost(TripView t) {
  final me = t.me;
  if (me == null) return const {};
  final out = <CostKind, double>{};
  for (final l in personBill(t, me.id).lines) {
    final k = CostKind.of(l.bill.category);
    out[k] = (out[k] ?? 0) + l.part;
  }
  return out;
}
