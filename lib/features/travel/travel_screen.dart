import 'package:ascent/shared/icons/app_icons.dart';
import '../../shared/widgets/row_chevron.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/utils/human_time.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_card.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/scroll_card.dart';
import 'bill_sheet.dart';
import 'booking/bookings_screen.dart';
import 'travel_ui.dart';
import 'trip_sheet.dart';
import 'visit_sheet.dart';

/// Travel: "I'm here" up top, then your trips, then every place you've been.
///
/// Opening it switches the Travel feature on, so its Home card can appear.
class TravelScreen extends ConsumerStatefulWidget {
  const TravelScreen({super.key});

  @override
  ConsumerState<TravelScreen> createState() => _TravelScreenState();
}

class _TravelScreenState extends ConsumerState<TravelScreen> {
  /// 0 = places by day, 1 = trips.
  int _tab = 0;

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

  /// One view: the trip card stays put; Places or Trips fill one card
  /// that scrolls inside itself.
  Widget _oneView(
    BuildContext context,
    List<TripView> trips,
    List<VisitRow> visits,
    TripView? live,
  ) {
    final g = context.glass;
    final t = context.tokens;
    Widget head(String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12, bottom: AppSpace.s4),
      child: Text(
        text.toUpperCase(),
        style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
      ),
    );
    final rows = <Widget>[];
    if (_tab == 0) {
      for (final (day, list) in _byDay(visits)) {
        rows.add(head(day));
        for (final (i, v) in list.indexed) {
          if (i > 0) rows.add(Divider(height: 1, color: g.line));
          rows.add(
            VisitRowTile(
              key: ValueKey('visit_${v.first.id}'),
              visit: v.first,
              repeats: v.skip(1).toList(),
            ),
          );
        }
      }
    } else {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final rest = trips.where((x) => x.id != live?.id).toList();
      final upcoming = rest
          .where(
            (x) => x.trip.startDay != null && x.trip.startDay!.isAfter(today),
          )
          .toList();
      final past = rest.where((x) => !upcoming.contains(x)).toList();
      for (final (title, list) in [
        ('Coming up', upcoming),
        ('Past trips', past),
      ]) {
        if (list.isEmpty) continue;
        rows.add(head(title));
        for (final (i, x) in list.indexed) {
          if (i > 0) rows.add(Divider(height: 1, color: g.line));
          rows.add(_TripRow(key: ValueKey('trip_${x.id}'), trip: x));
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        AppSpace.s16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HereCard(live: live),
          const NextBookingCard(),
          const SizedBox(height: AppSpace.s16),
          AscentSegmentedControl<int>(
            slim: true,
            selected: _tab,
            segments: [
              AscentSegment(value: 0, label: 'Places ${visits.length}'),
              AscentSegment(
                value: 1,
                label: 'Trips ${trips.where((x) => x.id != live?.id).length}',
              ),
            ],
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: AppSpace.s12),
          Expanded(
            child: GlassCard(
              key: const ValueKey('travel_list_card'),
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s4,
                AppSpace.s8,
                AppSpace.s4,
              ),
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        _tab == 0
                            ? 'Places you save appear here by day.'
                            : 'Trips you make appear here.',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                    )
                  : ScrollCard(
                      bare: true,
                      fill: true,
                      divider: false,
                      fadeColor: g.surface,
                      itemCount: rows.length,
                      itemBuilder: (_, i) => rows[i],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final trips = ref.watch(tripsProvider).value;
    final visits = ref.watch(recentVisitsProvider).value;
    final live = ref.watch(liveTripProvider);
    final loading = trips == null || visits == null;
    final empty = !loading && trips.isEmpty && visits.isEmpty;
    return AscentBackdrop(
      child: AscentScaffold(
        title: 'Travel',
        largeTitle: true,
        backgroundColor: Colors.transparent,
        actions: [
          AscentButton.icon(
            key: const ValueKey('travel_add_ticket'),
            icon: AppIcons.ticket,
            tooltip: 'Add a ticket or booking',
            semanticLabel: 'Add a ticket or booking',
            onPressed: () => context.open('/travel/add-booking'),
          ),
          AscentButton.icon(
            key: const ValueKey('travel_new_trip'),
            icon: AppIcons.add,
            tooltip: 'New trip',
            semanticLabel: 'New trip',
            onPressed: () => showTripSheet(context),
          ),
        ],
        body: loading
            ? const SizedBox.shrink()
            : empty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpace.s24),
                  child: EmptyState(
                    icon: AppIcons.place,
                    tint: travelTint(context),
                    title: 'Remember where you’ve been',
                    subtitle:
                        'Tap I’m here anywhere. Ascent fills in the place, '
                        'time and weather, then helps with bills and photos.',
                    actionLabel: 'I’m here',
                    onAction: () => showHereSheet(context),
                    starters: [
                      EmptyStarter(
                        label: 'I have a ticket',
                        icon: AppIcons.ticket,
                        onTap: () => context.open('/travel/add-booking'),
                      ),
                      EmptyStarter(
                        label: 'Plan a trip',
                        icon: AppIcons.luggage,
                        onTap: () => showTripSheet(context),
                      ),
                      EmptyStarter(
                        label: 'Add a place',
                        icon: AppIcons.editLocationAlt,
                        onTap: () => showAddPlaceSheet(context),
                      ),
                    ],
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, box) {
                  final roomy =
                      box.maxHeight >= 560 &&
                      MediaQuery.textScalerOf(context).scale(1) < 1.3;
                  if (roomy) return _oneView(context, trips, visits, live);
                  return ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.s16,
                      AppSpace.s8,
                      AppSpace.s16,
                      AppSpace.s40,
                    ),
                    children: [
                      HereCard(live: live),
                      const NextBookingCard(),
                      const SizedBox(height: AppSpace.s28),
                      ..._tripSections(context, trips, live),
                      if (visits.isNotEmpty) ...[
                        const _Heading('Places you’ve been'),
                        GlassCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpace.s16,
                            vertical: AppSpace.s4,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (day, list) in _byDay(visits)) ...[
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: AppSpace.s12,
                                    bottom: AppSpace.s4,
                                  ),
                                  child: Text(
                                    day.toUpperCase(),
                                    style: AscentTextStyles.eyebrow.copyWith(
                                      color: context.tokens.labelTertiary,
                                    ),
                                  ),
                                ),
                                for (final (i, v) in list.indexed) ...[
                                  if (i > 0) Divider(height: 1, color: g.line),
                                  VisitRowTile(
                                    key: ValueKey('visit_${v.first.id}'),
                                    visit: v.first,
                                    repeats: v.skip(1).toList(),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
    );
  }
}

/// Trips other than the live one: what is coming, then what is done.
List<Widget> _tripSections(
  BuildContext context,
  List<TripView> trips,
  TripView? live,
) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final rest = trips.where((t) => t.id != live?.id).toList();
  final upcoming =
      rest
          .where(
            (t) => t.trip.startDay != null && t.trip.startDay!.isAfter(today),
          )
          .toList()
        ..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));
  final past = rest.where((t) => !upcoming.contains(t)).toList();
  Widget group(String title, List<TripView> list) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Heading(title),
      GlassCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s16,
          vertical: AppSpace.s4,
        ),
        child: Column(
          children: [
            for (final (i, t) in list.indexed) ...[
              if (i > 0) Divider(height: 1, color: context.glass.line),
              _TripRow(key: ValueKey('trip_${t.id}'), trip: t),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpace.s28),
    ],
  );
  return [
    if (upcoming.isNotEmpty) group('Coming up', upcoming),
    if (past.isNotEmpty) group('Past trips', past),
  ];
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
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.s8, left: AppSpace.s4),
    child: Text(
      text,
      style: AscentTextStyles.homeTitle.copyWith(color: context.glass.ink),
    ),
  );
}

/// The top of Travel. On a trip: its day, dates, people, three numbers
/// and the next actions as real buttons. Otherwise: a plain question with
/// I'm here and Plan a trip.
class HereCard extends StatelessWidget {
  const HereCard({super.key, this.live});
  final TripView? live;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final trip = live;
    final actions = Wrap(
      spacing: AppSpace.s8,
      runSpacing: AppSpace.s8,
      children: [
        AscentButton.primary(
          key: const ValueKey('travel_here'),
          label: 'I’m here',
          icon: AppIcons.myLocation,
          compact: true,
          onPressed: () => showHereSheet(context),
        ),
        if (trip != null) ...[
          AscentButton.secondary(
            key: const ValueKey('travel_add_bill'),
            label: 'Add bill',
            icon: AppIcons.receiptLong,
            compact: true,
            onPressed: () => showBillSheet(context, tripId: trip.id),
          ),
          AscentButton.ghost(
            key: const ValueKey('travel_open_trip'),
            label: 'Open trip',
            icon: AppIcons.chevronRight,
            iconAtEnd: true,
            compact: true,
            onPressed: () => context.open('/travel/trip?id=${trip.id}'),
          ),
        ] else
          AscentButton.secondary(
            key: const ValueKey('travel_plan_trip'),
            label: 'Plan a trip',
            icon: AppIcons.luggage,
            compact: true,
            onPressed: () => showTripSheet(context),
          ),
      ],
    );
    if (trip == null) {
      return GlassCard(
        padding: const EdgeInsets.all(AppSpace.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Where are you right now?',
              style: AscentTextStyles.greeting.copyWith(
                color: t.label,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Tap I’m here at a café, a beach or a friend’s place. Ascent '
              'saves the place, time and weather, then helps with the bill '
              'and photos. Location turns off right after.',
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: AppSpace.s16),
            actions,
          ],
        ),
      );
    }
    final places = trip.visits.length;
    final owe = trip.myNet;
    return GlassCard(
      padding: const EdgeInsets.all(AppSpace.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'ON A TRIP · ${(trip.dayLabel(now) ?? '').toUpperCase()}',
            style: AscentTextStyles.eyebrow.copyWith(
              color: travelTint(context),
            ),
          ),
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => context.open('/travel/trip?id=${trip.id}'),
            child: Text(
              trip.trip.name,
              style: AscentTextStyles.greeting.copyWith(
                color: t.label,
                fontSize: 24,
              ),
            ),
          ),
          if (tripDates(trip.trip.startDay, trip.trip.endDay)
              case final d?) ...[
            const SizedBox(height: 2),
            Text(
              d,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ],
          const SizedBox(height: AppSpace.s12),
          PeopleRow(names: [for (final p in trip.people) p.name]),
          const SizedBox(height: AppSpace.s12),
          Row(
            children: [
              TravelStat(
                value: rupees(trip.total),
                label: 'spent',
                color: t.money,
              ),
              const SizedBox(width: 8),
              TravelStat(
                value: '$places',
                label: places == 1 ? 'place' : 'places',
                color: travelTint(context),
              ),
              const SizedBox(width: 8),
              TravelStat(
                value: owe.abs() < 0.01 ? 'Even' : rupees(owe.abs()),
                label: owe > 0.009
                    ? 'you owe'
                    : owe < -0.009
                    ? 'owed to you'
                    : 'all settled',
                color: owe > 0.009 ? t.warning : t.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s16),
          actions,
        ],
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final fmt = DateFormat('d MMM');
    final s = trip.trip.startDay;
    final e = trip.trip.endDay;
    final when = s == null
        ? null
        : e == null || e == s
        ? fmt.format(s)
        : '${fmt.format(s)} to ${fmt.format(e)}';
    final live = trip.dayLabel(DateTime.now());
    final sub = [
      live ?? when ?? '',
      if (trip.people.length > 1) '${trip.people.length} people',
      if (trip.visits.isNotEmpty)
        '${trip.visits.length} ${trip.visits.length == 1 ? 'place' : 'places'}',
      if (trip.total > 0) rupees(trip.total),
    ].where((x) => x.isNotEmpty).join(' · ');
    return InkWell(
      onTap: () => context.open('/travel/trip?id=${trip.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s12),
        child: Row(
          children: [
            const VisitTile(kind: 'transit'),
            const SizedBox(width: AppSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trip.trip.name,
                    style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
                  ),
                  Text(
                    sub,
                    style: AscentTextStyles.caption.copyWith(
                      color: live != null ? g.actionInk : g.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.s8),
            const RowChevron(),
          ],
        ),
      ),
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
  });
  final VisitRow visit;
  final String? trailing;

  /// Earlier visits to the same place on the same day.
  final List<VisitRow> repeats;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final times = DateFormat('h:mm a');
    final sub = [
      if (visit.area != null) visit.area!,
      if (repeats.isEmpty)
        humanWhen(visit.at)
      else
        '${repeats.length + 1} visits · '
            '${[visit, ...repeats].reversed.map((v) => times.format(v.at)).join(', ')}',
    ].join(' · ');
    return InkWell(
      onTap: () => showVisitSheet(context, visit.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s12),
        child: Row(
          children: [
            VisitTile(kind: visit.kind),
            const SizedBox(width: AppSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    visit.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
                  ),
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.caption.copyWith(
                      color: g.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              Text(
                trailing!,
                style: AscentTextStyles.tabular(
                  AscentTextStyles.caption,
                ).copyWith(color: g.ink),
              ),
            const SizedBox(width: AppSpace.s8),
            const RowChevron(),
          ],
        ),
      ),
    );
  }
}
