import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../travel/booking_service.dart';
import '../travel/travel_service.dart';
import '../travel/trip_checklist_engine.dart';
import '../travel/trip_itinerary.dart';
import 'notification_channels.dart';
import 'notification_copy.dart';
import 'notification_policy.dart';
import 'notification_service.dart';

/// A calm scheduled Travel reminder moment (zero PII, zero PNRs, zero ID numbers).
class TravelAlertMoment {
  const TravelAlertMoment({
    required this.at,
    required this.title,
    required this.lines,
    required this.payload,
  });

  final DateTime at;
  final String title;
  final List<String> lines;
  final String payload;
}

/// Central, budgeted scheduler for Ascent Travel checklist, packing-day-before,
/// and explicit Start Trip prompts:
/// - Plugs into [NotifyBudget] (`'travel'`, sharing the hard `8/day` cap)
/// - Respects [QuietHours]
/// - Groups simultaneous notices via [byMoment] (`10-min` window)
/// - Tracks actual slot count so cold start cancels only previously set IDs
/// - Debounced (600 ms) + single-flight coalesced
/// - Never includes PNRs, Aadhaar, Passport, or locked doc values
class TravelChecklistAlerts {
  const TravelChecklistAlerts(this.db, {NotificationService? service})
    : _service = service;

  final AppDatabase db;
  final NotificationService? _service;

  static const baseId = 870000;
  static const maxSlots = 12;
  static const _source = 'travel';
  static const _lastCountKey = 'travel_alerts_count_v1';

  static Timer? _debounce;
  static bool _syncing = false;
  static bool _queued = false;

  /// Pure planner computing upcoming Travel notifications for active trips.
  static List<TravelAlertMoment> planMoments({
    required List<TripView> trips,
    required Map<String, TripItinerary> itineraries,
    required Map<String, List<BookingView>> bookingsByTrip,
    required DateTime now,
    QuietHours? quiet,
  }) {
    final out = <TravelAlertMoment>[];
    final today = DateTime(now.year, now.month, now.day);

    DateTime safeTime(DateTime day, int hour, int minute) {
      final t = DateTime(day.year, day.month, day.day, hour, minute);
      if (quiet != null && quiet.covers(t)) {
        return DateTime(day.year, day.month, day.day, 9, 0);
      }
      return t;
    }

    for (final trip in trips) {
      if (trip.ended) continue;
      final it = itineraries[trip.id];
      if (it == null) continue;
      final bookings = bookingsByTrip[trip.id] ?? const <BookingView>[];
      final summary = computeTripPendingSummary(
        trip: trip,
        it: it,
        bookings: bookings,
        now: now,
      );
      final dep = earliestDepartureDate(trip, bookings);
      final name = trip.trip.name;

      // 1) Skipped bookings & "Before trip" prep digest (reminded cleanly till trip!).
      if (summary.beforeCount > 0) {
        final preview = summary.items
            .where((x) => !x.isPack)
            .take(3)
            .map((x) => x.title)
            .join(' · ');
        final targetRoute = summary.beforeCount == 1
            ? summary.items.firstWhere((x) => !x.isPack).route
            : '/travel/checklist?id=${trip.id}&tab=before';

        DateTime? nudgeAt;
        if (dep == null) {
          final created = DateTime(
            trip.trip.createdAt.year,
            trip.trip.createdAt.month,
            trip.trip.createdAt.day,
          );
          final candidate = safeTime(created.add(const Duration(days: 3)), 19, 0);
          if (candidate.isAfter(now)) nudgeAt = candidate;
        } else {
          final daysLeft = calendarDays(today, dep);
          if (daysLeft >= 2) {
            final tomorrow = safeTime(today.add(const Duration(days: 1)), 10, 0);
            if (tomorrow.isAfter(now) && !tomorrow.isAfter(dep)) {
              nudgeAt = tomorrow;
            }
          } else if (daysLeft == 1) {
            final eve = safeTime(today, 18, 0);
            if (eve.isAfter(now)) nudgeAt = eve;
          }
        }
        if (nudgeAt != null) {
          out.add(
            TravelAlertMoment(
              at: nudgeAt,
              title:
                  '$name · ${summary.beforeCount} ${summary.beforeCount == 1 ? 'item' : 'items'} left',
              lines: [preview],
              payload: targetRoute,
            ),
          );
        }
      }

      // 2) Day-before packing + physical ID carry reminder (e.g. 16th eve for 17th train!).
      if (dep != null) {
        final dayBefore = dep.subtract(const Duration(days: 1));
        final packAt = safeTime(dayBefore, 19, 30);
        if (packAt.isAfter(now)) {
          final lines = <String>[
            if (summary.packOpenCount > 0)
              '${summary.packOpenCount} packing ${summary.packOpenCount == 1 ? 'item' : 'items'} open',
            if (it.carryPhysicalIdReminder) 'Remember to carry your physical ID',
          ];
          if (lines.isNotEmpty) {
            out.add(
              TravelAlertMoment(
                at: packAt,
                title: 'Leaving for $name tomorrow',
                lines: lines,
                payload: '/travel/checklist?id=${trip.id}&tab=pack',
              ),
            );
          }
        }

        // 3) Explicit "Start trip?" prompt on departure morning (never auto-starts!).
        if (it.startedAt == null) {
          final startAt = safeTime(dep, 8, 30);
          if (startAt.isAfter(now)) {
            out.add(
              TravelAlertMoment(
                at: startAt,
                title: 'Ready to start $name?',
                lines: ['Tap to start your trip, or change dates if plans shifted.'],
                payload: '/travel/trip?id=${trip.id}',
              ),
            );
          }
        }

        // 4) Optional arrival check-in (only when user opted in during Ch 3).
        if (it.remindOnArrival && trip.trip.startDay != null) {
          final arrivalDay = DateTime(
            trip.trip.startDay!.year,
            trip.trip.startDay!.month,
            trip.trip.startDay!.day,
          );
          final arrivalAt = safeTime(arrivalDay, 10, 30);
          if (arrivalAt.isAfter(now)) {
            out.add(
              TravelAlertMoment(
                at: arrivalAt,
                title: 'Reached $name?',
                lines: ['Add a cab or metro ride anytime in Bills.'],
                payload: '/travel/bills?id=${trip.id}',
              ),
            );
          }
        }
      }
    }

    out.sort((a, b) => a.at.compareTo(b.at));
    final grouped = byMoment(out, (m) => m.at, window: notifyMoment);
    return [
      for (final g in grouped)
        g.length == 1
            ? g.first
            : TravelAlertMoment(
                at: g.first.at,
                title: '${g.length} travel updates',
                lines: [for (final x in g.take(3)) x.title],
                payload: g.first.payload,
              ),
    ];
  }

  /// Syncs scheduled Travel reminders safely (never throws in tests).
  Future<void> sync() async {
    if (_syncing) {
      _queued = true;
      return;
    }
    _syncing = true;
    final svc = _service ?? NotificationService.instance;
    try {
      await svc.batch(() async {
        final now = DateTime.now();
        final prefs = await SharedPreferences.getInstance();
        final quiet = QuietHours.read(prefs);
        final prevCount = (prefs.getInt(_lastCountKey) ?? maxSlots).clamp(
          0,
          maxSlots,
        );
        for (var i = 0; i < prevCount; i++) {
          await svc.cancel(baseId + i);
        }

        final travel = TravelService(db);
        final bookingsSvc = BookingService(db);
        final itStore = TripItineraryStore(prefs);
        final trips = await travel.trips();
        final itineraries = <String, TripItinerary>{
          for (final t in trips) t.id: itStore.read(t.id),
        };
        final bookingsByTrip = <String, List<BookingView>>{
          for (final t in trips)
            t.id: await bookingsSvc.bookings(tripId: t.id),
        };

        final moments = planMoments(
          trips: trips,
          itineraries: itineraries,
          bookingsByTrip: bookingsByTrip,
          now: now,
          quiet: quiet,
        );
        final budget = await NotifyBudget.open(now);
        final fitted = budget
            .fit<TravelAlertMoment>(_source, moments, (m) => m.at)
            .take(maxSlots)
            .toList();
        await budget.plan(_source, [for (final m in fitted) m.at]);
        await prefs.setInt(_lastCountKey, fitted.length);

        for (final (i, m) in fitted.indexed) {
          await svc.scheduleNotice(
            id: baseId + i,
            at: m.at,
            copy: NotificationCopy(m.title, m.lines, 'Travel'),
            channel: NotifyChannel.steps,
            payload: m.payload,
            exact: false,
          );
        }
      });
    } catch (_) {
      // No-op when plugin isn't registered (e.g. widget tests).
    } finally {
      _syncing = false;
      if (_queued) {
        _queued = false;
        syncSoon(db);
      }
    }
  }

  /// Debounced fire-and-forget helper so rapid edits trigger **1** sync.
  static void syncSoon(AppDatabase db) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      unawaited(TravelChecklistAlerts(db).sync());
    });
  }
}
