import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/settings_provider.dart';
import 'booking_providers.dart';
import 'booking_service.dart';
import 'ticket_parser.dart';
import 'travel_providers.dart';
import 'travel_service.dart';

/// A booking message, already picked out on the phone.
typedef TicketSmsRow = ({String id, String body});

/// The phone's booking messages. Personal messages never get this far.
abstract class TicketSmsGateway {
  Future<bool> granted();

  /// Shows Android's question; true when allowed.
  Future<bool> request();

  /// Booking messages since [since], newest first.
  Future<List<TicketSmsRow>> tickets({required DateTime since});
}

class DeviceTicketSmsGateway implements TicketSmsGateway {
  static const _channel = MethodChannel('ascent/sms');

  Future<bool> _ask(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> granted() => _ask('granted');

  @override
  Future<bool> request() => _ask('request');

  @override
  Future<List<TicketSmsRow>> tickets({required DateTime since}) async {
    final rows = await _channel.invokeListMethod<Map>('tickets', {
      'since': since.millisecondsSinceEpoch,
      'limit': 60,
    });
    return [
      for (final r in rows ?? const <Map>[])
        (id: '${r['id']}', body: '${r['body']}'),
    ];
  }
}

/// A ticket found in a message, and the trip it seems to belong to.
class FoundTicket {
  const FoundTicket(this.id, this.body, this.draft, this.trip);
  final String id, body;
  final TicketDraft draft;
  final TripView? trip;

  String get headline {
    final way = draft.from != null && draft.to != null
        ? '${draft.from} to ${draft.to}'
        : draft.to;
    return [?draft.number, ?(way ?? draft.title)].join(', ');
  }
}

/// Spots booking messages once the person has said yes, and offers each one
/// a single time. Nothing is added without a tap, no message is stored, and
/// Money's own bank messages switch is separate.
class TicketSms {
  TicketSms(this.gateway, this.bookings, this.prefs);
  final TicketSmsGateway gateway;
  final BookingService bookings;
  final SharedPreferences prefs;

  static const onKey = 'travel_ticket_sms_on';
  static const _askedKey = 'travel_ticket_sms_asked';
  static const _doneKey = 'travel_ticket_sms_done';

  bool get isOn => prefs.getBool(onKey) ?? false;

  /// Whether the person has answered, either way.
  bool get asked => isOn || (prefs.getBool(_askedKey) ?? false);

  Future<bool> turnOn() async {
    await prefs.setBool(_askedKey, true);
    if (!await gateway.granted() && !await gateway.request()) return false;
    await prefs.setBool(onKey, true);
    return true;
  }

  Future<void> turnOff() async {
    await prefs.setBool(_askedKey, true);
    await prefs.setBool(onKey, false);
  }

  /// This message is dealt with: added, or not wanted.
  Future<void> done(String id) => prefs.setStringList(
    _doneKey,
    {
      ...?prefs.getStringList(_doneKey),
      id,
    }.toList().reversed.take(200).toList().reversed.toList(),
  );

  Future<void> undone(String id) => prefs.setStringList(_doneKey, [
    for (final x in prefs.getStringList(_doneKey) ?? const <String>[])
      if (x != id) x,
  ]);

  /// The soonest ticket waiting to be added, or null. Reads at most the last
  /// four months: trains open two months ahead, flights are booked earlier.
  Future<FoundTicket?> find({DateTime? now}) async {
    if (!isOn || !await gateway.granted()) return null;
    final at = now ?? DateTime.now();
    final List<TicketSmsRow> rows;
    try {
      rows = await gateway.tickets(
        since: at.subtract(const Duration(days: 120)),
      );
    } catch (_) {
      return null;
    }
    final done = {...?prefs.getStringList(_doneKey)};
    final read = [
      for (final r in rows) (r, const TicketParser().parse(r.body, now: at)),
    ];
    // Saying no to a ticket covers its later messages too.
    String same(TicketDraft d) => '${d.ref} ${d.number ?? ''}';
    final dealt = {
      for (final (r, d) in read)
        if (done.contains(r.id)) same(d),
    };
    FoundTicket? best;
    for (final (r, d) in read) {
      final start = d.start;
      // Without its number, a day and a place it can't be told apart from
      // an advert, or from a ticket already here.
      if (d.ref == null || start == null) continue;
      if (d.to == null && d.title == null) continue;
      if (done.contains(r.id) || dealt.contains(same(d))) continue;
      final over = d.end ?? start.add(const Duration(days: 1));
      if (over.isBefore(at)) continue;
      if (best != null && !start.isBefore(best.draft.start!)) continue;
      if (await bookings.sameAs(d) != null) continue;
      best = FoundTicket(r.id, r.body, d, await bookings.tripFor(d));
    }
    return best;
  }
}

final ticketSmsGatewayProvider = Provider<TicketSmsGateway>(
  (_) => DeviceTicketSmsGateway(),
);

final ticketSmsProvider = Provider<TicketSms>(
  (ref) => TicketSms(
    ref.watch(ticketSmsGatewayProvider),
    ref.watch(bookingServiceProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);

/// What to offer now. Looks again when bookings or trips change, and when
/// the app comes back (see `TicketFoundCard`).
final foundTicketProvider = FutureProvider<FoundTicket?>((ref) {
  ref.watch(bookingChangesProvider);
  ref.watch(tripsProvider);
  return ref.watch(ticketSmsProvider).find();
});
