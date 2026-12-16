import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../app/theme/travel_palette.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/trip_plan_service.dart';
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import 'bill_sheet.dart';
import 'booking/bookings_screen.dart';
import 'booking/ticket_found.dart';
import 'booking/travel_look.dart';
import 'plan/plan_look.dart';
import 'plan/search_screen.dart';
import 'travel_ui.dart';
import 'trip_sheet.dart';
import 'visit_sheet.dart';

/// Travel: one question over a photo, "Where to next?". On a trip, the trip
/// itself takes that place. Below: what's coming, what's done, and every
/// place you've been.
///
/// Opening it switches the Travel feature on, so its Home card can appear.
class TravelScreen extends ConsumerStatefulWidget {
  const TravelScreen({super.key});

  @override
  ConsumerState<TravelScreen> createState() => _TravelScreenState();
}

class _TravelScreenState extends ConsumerState<TravelScreen> {
  /// Scrolled far enough that words would run under the clock.
  final _under = ValueNotifier(false);

  @override
  void dispose() {
    _under.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final features = ref.read(unlockedFeaturesProvider);
      if (!features.contains(AscentFeature.travel)) {
        ref
            .read(unlockedFeaturesProvider.notifier)
            .unlock(AscentFeature.travel)
            .ignore();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trips = ref.watch(tripsProvider).value;
    final visits = ref.watch(recentVisitsProvider).value;
    final live = ref.watch(liveTripProvider);
    if (trips == null || visits == null) {
      return Scaffold(backgroundColor: p.page);
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rest = trips.where((t) => t.id != live?.id).toList();
    final upcoming =
        rest.where((t) => t.trip.startDay?.isAfter(today) ?? false).toList()
          ..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));
    // A second trip on the same days is happening too, not past.
    final also = rest.where((t) => t.isLive(now)).toList();
    final past = rest
        .where((t) => !upcoming.contains(t) && !also.contains(t))
        .toList();
    final days = _byDay(visits);
    final empty = trips.isEmpty && visits.isEmpty;
    final lead = live ?? upcoming.firstOrNull;
    final photo = lead == null
        ? null
        : ref.watch(tripPlanProvider(lead.id)).value?.row.photo;
    final tall = MediaQuery.sizeOf(context).height;
    Widget pad(Widget child) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.s20),
      sliver: child,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: p.page,
        body: Stack(
          children: [
            NotificationListener<ScrollUpdateNotification>(
              onNotification: (n) {
                if (n.metrics.axis == Axis.vertical) {
                  _under.value = n.metrics.pixels > 90;
                }
                return false;
              },
              child: CustomScrollView(
                key: const ValueKey('travel_scroll'),
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: _Hero(
                      live: live,
                      photo: photo,
                      height: empty ? tall : tall * .68,
                    ),
                  ),
                  pad(
                    const SliverToBoxAdapter(
                      child: TicketFoundCard(invite: true),
                    ),
                  ),
                  pad(const SliverToBoxAdapter(child: NextBookingCard())),
                  if (also.isNotEmpty) ...[
                    pad(const _Heading('Also on now')),
                    pad(
                      SliverList.separated(
                        itemCount: also.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => _NextTrip(
                          key: ValueKey('trip_${also[i].id}'),
                          trip: also[i],
                        ),
                      ),
                    ),
                  ],
                  if (upcoming.isNotEmpty) ...[
                    pad(const _Heading('Coming up')),
                    pad(
                      SliverList.separated(
                        itemCount: upcoming.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => _NextTrip(
                          key: ValueKey('trip_${upcoming[i].id}'),
                          trip: upcoming[i],
                        ),
                      ),
                    ),
                  ],
                  if (visits.isNotEmpty) ...[
                    pad(
                      _Heading(
                        'Places you’ve been',
                        action: TravelRoundButton(
                          key: const ValueKey('travel_add_place'),
                          icon: AppIcons.addLocationAlt,
                          label: 'Add a place',
                          onTap: () => showAddPlaceSheet(context),
                        ),
                      ),
                    ),
                    for (final (day, list) in days) ...[
                      pad(
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 2),
                            child: Text(day, style: travelSmall(context)),
                          ),
                        ),
                      ),
                      pad(
                        SliverList.builder(
                          itemCount: list.length,
                          itemBuilder: (_, i) => VisitRowTile(
                            key: ValueKey('visit_${list[i].first.id}'),
                            visit: list[i].first,
                            repeats: list[i].skip(1).toList(),
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (past.isNotEmpty) ...[
                    pad(
                      _Heading(
                        'Past trips',
                        action: TravelChip(
                          'Passport',
                          key: const ValueKey('travel_passport'),
                          icon: AppIcons.photoLibrary,
                          onTap: () => context.open('/travel/plan/passport'),
                        ),
                      ),
                    ),
                    pad(
                      SliverList.builder(
                        itemCount: past.length,
                        itemBuilder: (_, i) => _TripRow(
                          key: ValueKey('trip_${past[i].id}'),
                          trip: past[i],
                        ),
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: empty
                          ? 0
                          : AppSpace.s40 + MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder(
              valueListenable: _under,
              builder: (context, on, _) => AnimatedOpacity(
                opacity: on ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: ColoredBox(
                  color: TravelPalette.dark.page,
                  child: SizedBox(
                    height: MediaQuery.paddingOf(context).top,
                    width: double.infinity,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Visits grouped by day ("Today", "Yesterday", "Fri 27 Nov"), newest
/// first.
/// Visits by day; repeat visits to the same place on one day become one
/// row (newest first), so "home" twice a day doesn't read as a duplicate.
List<(String, List<List<VisitRow>>)> _byDay(List<VisitRow> visits) {
  final out = <String, List<VisitRow>>{};
  for (final v in visits) {
    (out[humanDay(v.at)] ??= []).add(v);
  }
  return [for (final e in out.entries) (e.key, groupRepeatVisits(e.value))];
}

/// Groups visits with the same name and area, keeping first-seen order.
@visibleForTesting
List<List<VisitRow>> groupRepeatVisits(List<VisitRow> visits) {
  final groups = <String, List<VisitRow>>{};
  String key(VisitRow v) =>
      '${v.name.trim().toLowerCase()}|${(v.area ?? '').trim().toLowerCase()}';
  for (final v in visits) {
    (groups[key(v)] ??= []).add(v);
  }
  return [
    for (final g in groups.values) [...g]..sort((a, b) => b.at.compareTo(a.at)),
  ];
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpace.s28, bottom: AppSpace.s8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text, style: travelHead(context, size: 22)),
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}

/// The photo at the top. Between trips it asks where to go; on a trip it is
/// the trip: its day, what's spent, and the two things done most.
class _Hero extends StatelessWidget {
  const _Hero({required this.live, required this.photo, required this.height});
  final TripView? live;
  final String? photo;
  final double height;

  @override
  Widget build(BuildContext context) {
    final trip = live;
    final top = MediaQuery.paddingOf(context).top;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Stack(
        children: [
          Positioned.fill(
            child: trip == null && photo == null
                ? const InvitePhoto()
                : PlacePhoto(photo, full: true),
          ),
          const Positioned.fill(child: PhotoShade(low: .8)),
          SizedBox(
            width: double.infinity,
            child: Padding(
              padding: EdgeInsets.fromLTRB(8, top, 8, 0),
              child: Row(
                children: [
                  TravelRoundButton(
                    icon: AppIcons.arrowBack,
                    label: 'Back',
                    onPhoto: true,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  if (trip == null)
                    PhotoGlass(
                      key: const ValueKey('travel_here'),
                      onTap: () => showHereSheet(context),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            AppIcons.myLocation,
                            size: 19,
                            color: TravelPalette.onPhoto,
                          ),
                          const SizedBox(width: 8),
                          Text('I’m here', style: onPhotoSmall(context)),
                        ],
                      ),
                    )
                  else
                    TravelRoundButton(
                      key: const ValueKey('travel_add_ticket'),
                      icon: AppIcons.ticket,
                      label: 'Add a ticket or booking',
                      onPhoto: true,
                      onTap: () => context.open('/travel/add-booking'),
                    ),
                ],
              ),
            ),
          ),
          // Padding keeps the words clear of the buttons when text is large.
          Container(
            constraints: BoxConstraints(minHeight: height),
            alignment: Alignment.bottomLeft,
            padding: EdgeInsets.fromLTRB(
              AppSpace.s20,
              top + 72,
              AppSpace.s20,
              AppSpace.s20 +
                  (height >= MediaQuery.sizeOf(context).height
                      ? MediaQuery.paddingOf(context).bottom
                      : 0),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: trip == null ? _ask(context) : _trip(context, trip),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _ask(BuildContext context) => [
    Semantics(
      header: true,
      child: Text(
        'Where\nto next?',
        style: onPhotoTitle(
          context,
          math.min(46, MediaQuery.sizeOf(context).width * .125),
        ).copyWith(height: 1.04),
      ),
    ),
    const SizedBox(height: 10),
    Text(
      'A town, a temple, a beach, or a whole line like “Goa with Neha next Friday”.',
      style: onPhotoBody(context),
    ),
    const SizedBox(height: 18),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _HeroChip(
          'This weekend',
          key: const ValueKey('travel_weekend'),
          onTap: () => context.open('/travel/plan?weekend=1'),
        ),
        _HeroChip(
          'Near me',
          key: const ValueKey('travel_near'),
          onTap: () => context.open('/travel/plan?near=1'),
        ),
        _HeroChip(
          'I’ve already booked',
          key: const ValueKey('travel_add_ticket'),
          onTap: () => context.open('/travel/add-booking'),
        ),
        _HeroChip(
          'Just name a trip',
          key: const ValueKey('travel_new_trip'),
          onTap: () => showTripSheet(context),
        ),
      ],
    ),
    const SizedBox(height: 14),
    _search(context, 'Type any place'),
  ];

  Widget _search(BuildContext context, String hint) => PlaceBox(
    key: const ValueKey('travel_search'),
    onTap: () => context.open('/travel/plan'),
    onGo: () => context.open('/travel/plan'),
    child: Text(
      hint,
      style: AscentTextStyles.row.copyWith(
        color: context.travel.soft,
        fontSize: 18,
      ),
    ),
  );

  List<Widget> _trip(BuildContext context, TripView t) {
    final owe = t.myNet;
    final numbers = [
      (rupees(t.total), 'spent'),
      ('${t.visits.length}', t.visits.length == 1 ? 'place' : 'places'),
      // On your own there is nobody to be even with.
      if (t.people.length > 1)
        (
          owe.abs() < .01 ? 'Even' : rupees(owe.abs()),
          owe > .009
              ? 'you owe'
              : owe < -.009
              ? 'owed to you'
              : 'all settled',
        ),
    ];
    return [
      if (t.dayLabel(DateTime.now()) case final d?)
        Text(d, style: onPhotoSmall(context)),
      InkWell(
        key: const ValueKey('travel_open_trip'),
        onTap: () => context.open('/travel/trip?id=${t.id}'),
        child: Row(
          children: [
            Flexible(
              child: Text(t.trip.name, style: onPhotoTitle(context, 38)),
            ),
            const SizedBox(width: 6),
            const Icon(
              AppIcons.chevronRight,
              color: TravelPalette.onPhoto,
              size: 26,
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 26,
        runSpacing: 8,
        children: [
          for (final (n, what) in numbers)
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(n, style: onPhotoTitle(context, 23)),
                  Text(what, style: onPhotoSmall(context)),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 16),
      TravelButtons([
        TravelButton(
          'I’m here',
          key: const ValueKey('travel_here'),
          icon: AppIcons.myLocation,
          look: TravelButtonLook.photo,
          onTap: () => showHereSheet(context),
        ),
        TravelButton(
          'Add bill',
          key: const ValueKey('travel_add_bill'),
          icon: AppIcons.receiptLong,
          look: TravelButtonLook.honey,
          onTap: () => showBillSheet(context, tripId: t.id),
        ),
      ]),
      const SizedBox(height: 10),
      _search(context, 'Plan another trip'),
    ];
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PhotoGlass(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
    child: Text(
      label,
      style: AscentTextStyles.label.copyWith(
        color: TravelPalette.onPhoto,
        fontSize: 14.5,
      ),
    ),
  );
}

/// A trip to look forward to: its photo, name and how long to go.
class _NextTrip extends ConsumerWidget {
  const _NextTrip({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(tripPlanProvider(trip.id)).value;
    final now = DateTime.now();
    final n = DateTime.utc(
      trip.trip.startDay!.year,
      trip.trip.startDay!.month,
      trip.trip.startDay!.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final sub = [
      trip.dayLabel(now) ?? (n == 1 ? 'Tomorrow' : 'In $n days'),
      ?tripDates(trip.trip.startDay, trip.trip.endDay),
      if (trip.people.length > 1) '${trip.people.length} people',
    ].join(' · ');
    return Semantics(
      button: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned.fill(child: PlacePhoto(plan?.row.photo, full: true)),
            const Positioned.fill(child: PhotoShade(low: .95)),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => context.open('/travel/trip?id=${trip.id}'),
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 168),
                  alignment: Alignment.bottomLeft,
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trip.trip.name, style: onPhotoTitle(context, 25)),
                      Text(sub, style: onPhotoSmall(context)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM');
    final s = trip.trip.startDay;
    final e = trip.trip.endDay;
    final when = s == null
        ? null
        : e == null || e == s
        ? fmt.format(s)
        : '${fmt.format(s)} to ${fmt.format(e)}';
    return TravelRow(
      leading: const TravelIcon(AppIcons.luggage, tone: TravelTone.honey),
      title: trip.trip.name,
      sub: [
        ?when,
        if (trip.people.length > 1) '${trip.people.length} people',
        if (trip.visits.isNotEmpty)
          '${trip.visits.length} ${trip.visits.length == 1 ? 'place' : 'places'}',
        if (trip.total > 0) rupees(trip.total),
      ].join(' · '),
      end: const TravelArrow(),
      onTap: () => context.open('/travel/trip?id=${trip.id}'),
    );
  }
}

/// One visit in a list: icon, name, area and when.
class VisitRowTile extends StatelessWidget {
  const VisitRowTile({
    super.key,
    required this.visit,
    this.trailing,
    this.repeats = const [],
    this.line = true,
  });
  final bool line;
  final VisitRow visit;
  final String? trailing;

  /// Earlier visits to the same place on the same day.
  final List<VisitRow> repeats;

  @override
  Widget build(BuildContext context) {
    final times = DateFormat('h:mm a');
    return TravelRow(
      line: line,
      leading: VisitTile(kind: visit.kind, size: 42),
      title: visit.name,
      sub: [
        ?visit.area,
        if (repeats.isEmpty)
          humanWhen(visit.at)
        else
          '${repeats.length + 1} visits · '
              '${[visit, ...repeats].reversed.map((v) => times.format(v.at)).join(', ')}',
      ].join(' · '),
      end: trailing == null
          ? const TravelArrow()
          : Text(trailing!, style: travelStrong(context)),
      onTap: () => showVisitSheet(context, visit.id),
    );
  }
}
