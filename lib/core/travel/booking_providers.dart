import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_service.dart';
import '../notifications/reminder_alert_sync.dart';
import '../providers/database_provider.dart';
import '../providers/local_day_provider.dart';
import '../providers/settings_provider.dart';
import 'booking_service.dart';
import 'travel_providers.dart';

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

/// Whether the phone lets Ascent ring, and the question that asks for it.
final travelAlertsAllowedProvider = Provider<Future<bool> Function()>(
  (ref) => NotificationService.instance.areNotificationsEnabled,
);
final travelAskAlertsProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final ok = await NotificationService.instance.requestPermissions();
    // Reminders saved while it was off can ring now.
    if (ok) {
      await ReminderAlertSync.device(
        ref.read(databaseProvider),
      ).sync(onlyPending: true);
    }
    return ok;
  },
);
final travelAlertsOnProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(travelAlertsAllowedProvider)(),
);

/// True from a day before a booking leaves until the trip is over: Travel
/// then comes first on Home.
final travelComesFirstProvider = Provider<bool>((ref) {
  ref.watch(localHourProvider);
  if (ref.watch(liveTripProvider) != null) return true;
  final next = ref.watch(nextBookingProvider).value;
  return next != null &&
      next.row.startAt.isBefore(DateTime.now().add(const Duration(days: 1)));
});

/// Tickets another app shared with Ascent, or spotted in a message, waiting
/// for the add screen.
typedef HandedTickets = ({List<String> files, String? text, String? sms});

class SharedTickets extends Notifier<HandedTickets?> {
  @override
  HandedTickets? build() => null;

  /// [sms] is the message it was found in, if Ascent spotted it.
  void put({List<String> files = const [], String? text, String? sms}) =>
      state = (files: files, text: text, sms: sms);

  /// Hands them over once.
  HandedTickets? take() {
    final s = state;
    state = null;
    return s;
  }
}

final sharedTicketsProvider = NotifierProvider<SharedTickets, HandedTickets?>(
  SharedTickets.new,
);
