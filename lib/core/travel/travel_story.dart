/// What a trip needs next, its numbers for the end-of-trip story, and a
/// plain-text summary to share. Pure, so screens and tests agree.
library;

import 'package:intl/intl.dart';

import 'travel_service.dart';
import '../database/app_database.dart';
import 'travel_split.dart';
import 'trip_money.dart' show onlyFor;
import 'trip_share.dart';

/// The one thing the trip page suggests doing now.
enum NextStepKind { addPlace, addBill, addNote, settle, endTrip }

class TripNextStep {
  const TripNextStep(this.kind, this.label, {this.visitId});
  final NextStepKind kind;
  final String label;

  /// The place the step is about, when there is one.
  final String? visitId;
}

String _inr(double v) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
).format(v.round());

/// The most useful next step, or null when nothing is pending.
///
/// Order: a place with no bill from today, places without a note, the
/// first place of a live trip, settling up once spending stops, and ending
/// a trip whose last day has passed.
TripNextStep? nextTripStep(TripView t, DateTime now) {
  if (t.ended) {
    final settle = t.settlements;
    if (settle.isEmpty) return null;
    final sum = settle.fold<double>(0, (s, x) => s + x.amount);
    return TripNextStep(
      NextStepKind.settle,
      'Settle up ${_inr(sum)} in ${settle.length} '
      '${settle.length == 1 ? 'payment' : 'payments'}',
    );
  }
  final today = DateTime(now.year, now.month, now.day);
  final live = t.isLive(now);
  if (live && t.visits.isEmpty) {
    return const TripNextStep(
      NextStepKind.addPlace,
      'Tap I’m here at your first stop',
    );
  }
  final billed = {
    for (final e in t.expenses)
      if (e.visitId != null) e.visitId,
  };
  final unbilled = t.visits.where(
    (v) =>
        !billed.contains(v.id) &&
        !v.settled &&
        !v.at.isBefore(today) &&
        (v.kind == 'food' || v.kind == 'stay' || v.kind == 'shop'),
  );
  if (unbilled.isNotEmpty) {
    final v = unbilled.last;
    return TripNextStep(
      NextStepKind.addBill,
      'Add the bill for ${v.name}',
      visitId: v.id,
    );
  }
  final noNote = t.visits.where((v) => (v.note ?? '').trim().isEmpty).toList();
  final end = t.trip.endDay;
  if (end != null && today.isAfter(end)) {
    return const TripNextStep(
      NextStepKind.endTrip,
      'The trip is over. End it to see the summary',
    );
  }
  if (noNote.length >= 2) {
    return TripNextStep(
      NextStepKind.addNote,
      '${noNote.length} places have no note yet',
      visitId: noNote.first.id,
    );
  }
  if (!live && t.people.length > 1 && t.settlements.isNotEmpty) {
    final sum = t.settlements.fold<double>(0, (s, x) => s + x.amount);
    return TripNextStep(NextStepKind.settle, 'Settle up ${_inr(sum)}');
  }
  return null;
}

/// The numbers for the end-of-trip story.
class TripStats {
  const TripStats({
    required this.days,
    required this.places,
    required this.total,
    required this.perPerson,
    required this.topCategory,
    required this.topKind,
    required this.photos,
  });
  final int days, places, photos;
  final double total, perPerson;
  final BillCategory? topCategory;
  final String? topKind;
}

TripStats tripStats(TripView t, {int photos = 0}) {
  final s = t.trip.startDay;
  final e = t.trip.endDay ?? t.visits.lastOrNull?.at ?? s;
  final days = s == null || e == null
      ? 1
      : DateTime.utc(
              e.year,
              e.month,
              e.day,
            ).difference(DateTime.utc(s.year, s.month, s.day)).inDays +
            1;
  final cats = t.byCategory.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final kinds = <String, int>{};
  for (final v in t.visits) {
    if (v.kind != null) kinds[v.kind!] = (kinds[v.kind!] ?? 0) + 1;
  }
  final topKind =
      (kinds.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .firstOrNull
          ?.key;
  return TripStats(
    days: days < 1 ? 1 : days,
    places: t.visits.length,
    total: t.total,
    perPerson: t.people.isEmpty ? t.total : t.total / t.people.length,
    topCategory: cats.firstOrNull?.key,
    topKind: topKind,
    photos: photos,
  );
}

/// The whole trip in a sentence or two, only from what was kept: what you
/// saw, how the money went, and your medicines.
String tripVerdict(
  TripView t, {
  List<TripStopRow> stops = const [],
  (int, int) doses = (0, 0),
}) {
  final (seen, all) = tripSeen(t, stops);
  final left = t.trip.budget == null ? null : t.trip.budget! - t.total;
  final out = [
    if (all > 0)
      seen == all
          ? 'You saw all $all places you planned'
          : 'You saw $seen of $all places'
    else if (seen > 0)
      'You saved $seen ${seen == 1 ? 'place' : 'places'}',
    if (left != null && t.total > 0)
      left >= 0
          ? 'came home ${_inr(left)} under budget'
          : 'spent ${_inr(-left)} over budget',
    if (doses.$2 > 0)
      doses.$1 == doses.$2
          ? 'took every medicine'
          : 'took ${doses.$1} of ${doses.$2} medicines',
  ];
  if (out.isEmpty) return 'A quiet trip. Nothing was saved along the way.';
  final text = out.length == 1
      ? out.single
      : '${out.sublist(0, out.length - 1).join(', ')} and ${out.last}';
  return '${text[0].toUpperCase()}${text.substring(1)}.';
}

/// Places seen, of those planned (none planned: just the places saved).
(int, int) tripSeen(TripView t, List<TripStopRow> stops) {
  final planned = stops.where((s) => s.day != null).toList();
  return planned.isEmpty
      ? (t.visits.length, 0)
      : (planned.where((s) => tripSaw(t, s)).length, planned.length);
}

/// Ticked off, or saved with I'm here.
bool tripSaw(TripView t, TripStopRow s) =>
    s.doneAt != null ||
    t.visits.any((v) => v.name.toLowerCase() == s.name.toLowerCase());

/// A WhatsApp-ready summary: the trip, its places, what was spent and who
/// pays whom.
///
/// [me] is what friends call you. What was only yours is left out: it is
/// nobody else's business, and it changes nothing about who owes whom.
String tripSummaryText(TripView t, {String me = 'me'}) {
  final s = tripStats(t);
  String name(String? id) => id == t.me?.id ? me : t.nameOf(id);
  final own = <String, double>{};
  for (final e in t.expenses) {
    if (e.kind == 'expense' && e.paidBy != null && onlyFor(t, e, e.paidBy)) {
      own[e.paidBy!] = (own[e.paidBy!] ?? 0) + e.amount;
    }
  }
  final shared = t.total - own.values.fold<double>(0, (a, b) => a + b);
  final f = DateFormat('d MMM');
  final b = StringBuffer()
    ..writeln('✈️ ${t.trip.name}')
    ..writeln(
      [
        if (t.trip.startDay != null) f.format(t.trip.startDay!),
        if (t.trip.endDay != null) f.format(t.trip.endDay!),
      ].join(' – '),
    )
    ..writeln(
      '${s.days} ${s.days == 1 ? 'day' : 'days'} · ${s.places} '
      '${s.places == 1 ? 'place' : 'places'} · ${_inr(t.people.length > 1 ? shared : s.total)} spent',
    );
  if (t.visits.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Places');
    for (final v in t.visits) {
      b.writeln('• ${v.name}');
    }
  }
  if (t.people.length > 1) {
    b
      ..writeln()
      ..writeln('Who spent what');
    for (final p in t.people) {
      b.writeln(
        '• ${name(p.id)}: paid ${_inr(t.paidBy(p.id) - (own[p.id] ?? 0))}, '
        'share ${_inr(t.shareOf(p.id) - (own[p.id] ?? 0))}',
      );
    }
    final settle = t.settlements;
    b
      ..writeln()
      ..writeln(settle.isEmpty ? 'Everyone is even.' : 'To settle up');
    for (final x in settle) {
      b.writeln('• ${name(x.from)} pays ${name(x.to)} ${_inr(x.amount)}');
    }
  }
  b
    ..writeln()
    ..write('Made with Ascent');
  return b.toString();
}

bool _on(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// One day in plain sentences, from what was saved: places in order, then
/// what it cost. Only facts, never a mood Ascent couldn't know. Null when
/// nothing was saved that day.
String? dayStory(TripView t, DateTime day) {
  final at = DateFormat('h:mm a');
  final seen = t.visits.where((v) => _on(v.at, day)).toList()
    ..sort((a, b) => a.at.compareTo(b.at));
  final names = <String>[];
  for (final v in seen) {
    if (names.isEmpty || names.last != v.name) names.add(v.name);
  }
  final bills = t.expenses
      .where((e) => e.kind == 'expense' && _on(e.at, day))
      .toList();
  if (names.isEmpty && bills.isEmpty) return null;
  String list(List<String> x) => x.length == 1
      ? x.single
      : '${x.sublist(0, x.length - 1).join(', ')} and ${x.last}';
  final out = <String>[];
  if (names.isNotEmpty) {
    out.add(
      'Started at ${names.first}, ${at.format(seen.first.at).toLowerCase()}.',
    );
    if (names.length > 1) out.add('Then ${list(names.sublist(1))}.');
  }
  if (bills.isNotEmpty) {
    bills.sort((a, b) => b.amount.compareTo(a.amount));
    final sum = bills.fold<double>(0, (a, b) => a + b.amount);
    out.add(
      bills.length == 1
          ? '${bills.single.title} was ${_inr(sum)}.'
          : '${_inr(sum)} spent, most of it on ${bills.first.title}.',
    );
  }
  return out.join(' ');
}

/// The whole trip as a PDF to keep: each day, its photos and its line.
List<PdfBlock> storyPdf(
  TripView t, {
  required Map<DateTime, String> lines,
  required List<VisitPhotoRow> photos,
  String? cover,
  String? verdict,
}) {
  final f = DateFormat('EEE d MMM');
  final s = tripStats(t, photos: photos.length);
  final days = {
    for (final v in t.visits) DateTime(v.at.year, v.at.month, v.at.day),
    ...lines.keys,
  }.toList()..sort();
  final first = cover ?? photos.firstOrNull?.path;
  return [
    if (first != null) pdfPhoto(first),
    pdfTitle(t.trip.name),
    pdfText(
      [
        if (t.trip.startDay != null) f.format(t.trip.startDay!),
        if (t.trip.endDay case final e?
            when t.trip.startDay != null && !_on(e, t.trip.startDay!))
          'to ${f.format(e)}',
      ].join(' '),
    ),
    pdfText(
      '${s.days} ${s.days == 1 ? 'day' : 'days'}, ${s.places} '
      '${s.places == 1 ? 'place' : 'places'}',
    ),
    if (verdict != null) pdfText(verdict),
    for (final d in days) ...[
      pdfHead(f.format(d)),
      ?lines[d] == null ? null : pdfText(lines[d]!),
      for (final v in t.visits)
        if (_on(v.at, d)) ...[
          pdfRow(
            v.name,
            sub: (v.note ?? '').trim().isEmpty ? v.area : v.note,
            end: DateFormat('h:mm a').format(v.at).toLowerCase(),
          ),
          for (final x in photos.where((x) => x.visitId == v.id).take(2))
            if (x.path != first) pdfPhoto(x.path),
        ],
    ],
  ];
}
