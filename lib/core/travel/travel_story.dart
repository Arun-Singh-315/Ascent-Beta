/// What a trip needs next, its numbers for the end-of-trip story, and a
/// plain-text summary to share. Pure, so screens and tests agree.
library;

import 'package:intl/intl.dart';

import 'travel_service.dart';
import 'travel_split.dart';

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

/// A WhatsApp-ready summary: the trip, its places, what was spent and who
/// pays whom.
String tripSummaryText(TripView t) {
  final s = tripStats(t);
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
      '${s.places == 1 ? 'place' : 'places'} · ${_inr(s.total)} spent',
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
        '• ${p.name}: paid ${_inr(t.paidBy(p.id))}, share ${_inr(t.shareOf(p.id))}',
      );
    }
    final settle = t.settlements;
    b
      ..writeln()
      ..writeln(settle.isEmpty ? 'Everyone is even.' : 'To settle up');
    for (final x in settle) {
      b.writeln(
        '• ${t.nameOf(x.from)} pays ${t.nameOf(x.to)} ${_inr(x.amount)}',
      );
    }
  }
  b
    ..writeln()
    ..write('Made with Ascent');
  return b.toString();
}
