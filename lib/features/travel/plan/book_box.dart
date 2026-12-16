import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';

/// Apps for this trip's [what], filled in from the plan.
List<BookingApp> appsFor(TripPlan p, BookFor what) {
  final air = what == BookFor.fly;
  return bookingApps(
    what,
    place: p.row.place,
    from: p.row.fromPlace,
    fromHub: air ? p.facts.fromAirport : p.facts.fromStation,
    toHub: air ? p.facts.airport : p.facts.station,
    start: p.start,
    end: p.days.last,
    india: p.india,
    people: p.trip.people.length,
    lat: p.row.lat,
    lon: p.row.lon,
  );
}

/// Opens [app]: on the trip's search when its link carries one, else the
/// app itself, else its website.
Future<void> openBookingApp(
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
}

/// One app to book with, the rest a tap away.
class BookBox extends ConsumerStatefulWidget {
  const BookBox({super.key, required this.apps, required this.verb});
  final List<BookingApp> apps;

  /// "Find trains", "Find a room".
  final String verb;
  @override
  ConsumerState<BookBox> createState() => _BookBoxState();
}

class _BookBoxState extends ConsumerState<BookBox> {
  bool _more = false;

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
              onTap: () => openBookingApp(context, ref, a),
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
