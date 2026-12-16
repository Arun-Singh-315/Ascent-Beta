import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import 'booking_service.dart';

const _ticketNamesKey = 'travel_my_ticket_names';

/// Remembers that [name] on a ticket is the person themself.
Future<void> rememberMyTicketName(SharedPreferences prefs, String name) =>
    prefs.setStringList(
      _ticketNamesKey,
      {...?prefs.getStringList(_ticketNamesKey), name}.toList(),
    );

final bookingServiceProvider = Provider<BookingService>(
  (ref) => BookingService(
    ref.watch(databaseProvider),
    myTicketNames: () =>
        ref.read(sharedPreferencesProvider).getStringList(_ticketNamesKey) ??
        const [],
  ),
);

/// Ticks whenever a booking, seat, original or stop changes.
final bookingChangesProvider = StreamProvider<int>((ref) {
  var n = 0;
  return ref.watch(bookingServiceProvider).changes().map((_) => ++n);
});

final bookingProvider = FutureProvider.autoDispose.family<BookingView?, String>(
  (ref, id) {
    ref.watch(bookingChangesProvider);
    return ref.watch(bookingServiceProvider).booking(id);
  },
);

final tripBookingsProvider = FutureProvider.autoDispose
    .family<List<BookingView>, String>((ref, tripId) {
      ref.watch(bookingChangesProvider);
      return ref.watch(bookingServiceProvider).bookings(tripId: tripId);
    });

final tripStopsProvider = FutureProvider.autoDispose
    .family<List<TripStopRow>, String>((ref, tripId) {
      ref.watch(bookingChangesProvider);
      return ref.watch(bookingServiceProvider).stops(tripId);
    });

/// The soonest booking not over yet (Home and the top of Travel).
final nextBookingProvider = FutureProvider<BookingView?>((ref) {
  ref.watch(bookingChangesProvider);
  return ref.watch(bookingServiceProvider).next();
});

/// Tickets another app shared with Ascent, waiting for the add screen.
class SharedTickets extends Notifier<({List<String> files, String? text})?> {
  @override
  ({List<String> files, String? text})? build() => null;
  void put({List<String> files = const [], String? text}) =>
      state = (files: files, text: text);

  /// Hands them over once.
  ({List<String> files, String? text})? take() {
    final s = state;
    state = null;
    return s;
  }
}

final sharedTicketsProvider =
    NotifierProvider<SharedTickets, ({List<String> files, String? text})?>(
      SharedTickets.new,
    );
