import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';

/// What to look for when going by [w]; null when there is nothing to book.
BookFor? wayBook(TripWay? w) => switch (w) {
  TripWay.train => BookFor.train,
  TripWay.fly => BookFor.fly,
  TripWay.bus => BookFor.bus,
  _ => null,
};

/// Apps for this trip's [what], filled in from the plan; [back] for the
/// journey home.
List<BookingApp> appsFor(TripPlan p, BookFor what, {bool back = false}) {
  final air = what == BookFor.fly;
  final home = air ? p.facts.fromAirport : p.facts.fromStation;
  final away = air ? p.facts.airport : p.facts.station;
  return bookingApps(
    what,
    place: back ? p.row.fromPlace ?? 'home' : p.row.place,
    from: back ? p.row.place : p.row.fromPlace,
    fromHub: back ? away : home,
    toHub: back ? home : away,
    start: back ? p.days.last : p.start,
    end: p.days.last,
    india: p.india,
    people: p.trip.people.length,
    lat: p.row.lat,
    lon: p.row.lon,
  );
}

/// Opens [app]: on the trip's search when its link carries one, else the
/// app itself, else its website.
/// False when nothing on the phone could.
Future<bool> openBookingApp(
  BuildContext context,
  WidgetRef ref,
  BookingApp app,
) async {
  AscentHaptics.lightImpact();
  final apps = ref.read(openAppsProvider);
  final ok =
      (!app.filled && app.package != null && await apps.launch(app.package!)) ||
      await apps.view(app.uri, package: app.package);
  if (!ok && context.mounted) {
    AscentSnackBar.error(
      context,
      message: 'Couldn’t open ${app.name}. Is there a browser on this phone?',
    );
  }
  return ok;
}

/// One app to book with, the rest a tap away.
class BookBox extends ConsumerStatefulWidget {
  const BookBox({
    super.key,
    required this.trip,
    required this.what,
    required this.apps,
    required this.verb,
  });
  final List<BookingApp> apps;
  final String trip;
  final BookFor what;

  /// "Find trains", "Find a room".
  final String verb;
  @override
  ConsumerState<BookBox> createState() => _BookBoxState();
}

class _BookBoxState extends ConsumerState<BookBox> {
  bool _more = false;
  AppLifecycleListener? _away;

  @override
  void dispose() {
    _away?.dispose();
    super.dispose();
  }

  /// Opens the app, and has "Did it go through?" waiting on the way back.
  Future<void> _open(BookingApp a) async {
    _away?.dispose();
    _away = AppLifecycleListener(
      onHide: () {
        _away?.dispose();
        _away = null;
        if (!mounted) return;
        context.open(
          '/travel/plan/booked?id=${widget.trip}&what=${widget.what.name}&app=${Uri.encodeComponent(a.name)}',
        );
      },
    );
    if (!await openBookingApp(context, ref, a)) {
      _away?.dispose();
      _away = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final shown = _more ? widget.apps : widget.apps.take(1);
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(22),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, a) in shown.indexed)
            TravelRow(
              key: ValueKey('book_app_$i'),
              line: i < shown.length - 1,
              title: i == 0 ? '${widget.verb} on ${a.name}' : a.name,
              sub: a.note,
              end: Icon(AppIcons.openInNew, size: 19, color: p.leafInk),
              onTap: () => _open(a),
            ),
          if (!_more && widget.apps.length > 1)
            InkWell(
              key: const ValueKey('book_more'),
              onTap: () => setState(() => _more = true),
              child: SizedBox(
                height: 44,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('More apps', style: travelSmall(context)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
