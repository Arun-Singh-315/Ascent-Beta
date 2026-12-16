import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../database/app_database.dart' show TripCheckRow;
import 'trip_plan_service.dart';

/// One piece of a shared PDF.
typedef PdfBlock = Map<String, Object?>;
PdfBlock pdfTitle(String t) => {'kind': 'title', 'text': t};
PdfBlock pdfHead(String t) => {'kind': 'head', 'text': t};
PdfBlock pdfText(String t) => {'kind': 'text', 'text': t};
PdfBlock pdfRow(String t, {String? sub, String? end, bool strong = false}) => {
  'kind': 'row',
  'text': t,
  'sub': ?sub,
  'end': ?end,
  'strong': strong,
};
PdfBlock pdfPhoto(String path) => {'kind': 'photo', 'path': path};

/// A small square picture, kept sharp: a payment code.
PdfBlock pdfSquare(String path) => {'kind': 'square', 'path': path};

/// Files out of Travel. Swapped in tests.
class TripFiles {
  const TripFiles();
  static const _channel = MethodChannel('ascent/pdf');

  /// Writes a PDF to the private cache; null when the phone couldn't.
  Future<String?> pdf(String name, List<PdfBlock> blocks) async {
    try {
      return await _channel.invokeMethod<String>('write', {
        'name': name,
        'blocks': blocks,
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> send(String path, {String? text}) =>
      SharePlus.instance.share(ShareParams(files: [XFile(path)], text: text));
}

final tripFilesProvider = Provider<TripFiles>((_) => const TripFiles());

final _day = DateFormat('EEE d MMM');
String _clock(int m) => DateFormat(
  'h:mm a',
).format(DateTime(2000, 1, 1, m ~/ 60, m % 60)).toLowerCase();

/// The plan as a message that reads well in WhatsApp. Bookings show only
/// what friends need: no PNR, phone or price (a booking's own Share sends
/// those).
String planShareText(TripPlan p) {
  final end = p.days.last;
  return [
    '*${p.trip.trip.name}*',
    '${_day.format(p.start)} to ${_day.format(end)}',
    if (p.trip.people.length > 1)
      'Going: ${p.trip.people.map((x) => x.isMe ? 'me' : x.name).join(', ')}',
    for (final b in p.bookings)
      if (!b.cancelled) '${_day.format(b.row.startAt)}: ${b.headline}',
    for (final d in p.days)
      if (p.on(d).isNotEmpty) ...[
        '',
        '*${_day.format(d)}*',
        for (final s in p.on(d))
          '${s.startMin == null ? '' : '${_clock(s.startMin!)}  '}${s.name}',
      ],
    '',
    'Map: https://www.google.com/maps/search/?api=1&query=${p.row.lat},${p.row.lon}',
  ].join('\n');
}

/// A list to send round, with who has what.
String listShareText(TripPlan p, List<TripCheckRow> list) => [
  '*${p.trip.trip.name}: the list*',
  for (final c in list)
    [
      c.doneAt == null ? '☐' : '☑',
      c.title,
      if (p.trip.people.where((x) => x.id == c.personId).firstOrNull
          case final who?)
        '(${who.isMe ? 'me' : who.name})',
    ].join(' '),
].join('\n');

/// The plan as a PDF to keep or print. [me] is how friends know the person.
List<PdfBlock> planPdf(TripPlan p, {String? photo, String? me}) => [
  if (photo != null) pdfPhoto(photo),
  pdfTitle(p.trip.trip.name),
  pdfText('${_day.format(p.start)} to ${_day.format(p.days.last)}'),
  if (p.trip.people.length > 1)
    pdfText(
      'Going: ${p.trip.people.where((x) => !x.isMe || me != null).map((x) => x.isMe ? me! : x.name).join(', ')}',
    ),
  if (p.bookings.any((b) => !b.cancelled)) ...[
    pdfHead('Booked'),
    for (final b in p.bookings)
      if (!b.cancelled)
        pdfRow(b.headline, sub: b.seatLine, end: _day.format(b.row.startAt)),
  ],
  for (final d in p.days)
    if (p.on(d).isNotEmpty) ...[
      pdfHead(_day.format(d)),
      if (p.facts.on(d) case final w? when !p.facts.lastYear)
        pdfText(
          '${w.high}° by day, ${w.low}° at night${w.rain >= 1 ? ', rain likely' : ''}',
        ),
      for (final s in p.on(d))
        pdfRow(
          s.name,
          sub: s.about,
          end: s.startMin == null ? null : _clock(s.startMin!),
        ),
    ],
];
