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
import 'bill_sheet.dart';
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
            key: const ValueKey('travel_new_trip'),
            icon: Icons.add_rounded,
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
                    icon: Icons.place_outlined,
                    tint: travelTint(context),
                    title: 'Remember where you’ve been',
                    subtitle:
                        'Tap I’m here anywhere. Ascent fills in the place, '
                        'time and weather, then helps with bills and photos.',
                    actionLabel: 'I’m here',
                    onAction: () => showHereSheet(context),
                    starters: [
                      EmptyStarter(
                        label: 'Plan a trip',
                        icon: Icons.luggage_outlined,
                        onTap: () => showTripSheet(context),
                      ),
                      EmptyStarter(
                        label: 'Add a place',
                        icon: Icons.edit_location_alt_outlined,
                        onTap: () => showAddPlaceSheet(context),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s8,
                  AppSpace.s16,
                  AppSpace.s40,
                ),
                children: [
                  HereCard(live: live),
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
                                key: ValueKey('visit_${v.id}'),
                                visit: v,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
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
List<(String, List<VisitRow>)> _byDay(List<VisitRow> visits) {
  final out = <String, List<VisitRow>>{};
  for (final v in visits) {
    (out[humanDay(v.at)] ??= []).add(v);
  }
  return [for (final e in out.entries) (e.key, e.value)];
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
          icon: Icons.my_location_rounded,
          compact: true,
          onPressed: () => showHereSheet(context),
        ),
        if (trip != null) ...[
          AscentButton.secondary(
            key: const ValueKey('travel_add_bill'),
            label: 'Add bill',
            icon: Icons.receipt_long_outlined,
            compact: true,
            onPressed: () => showBillSheet(context, tripId: trip.id),
          ),
          AscentButton.ghost(
            key: const ValueKey('travel_open_trip'),
            label: 'Open trip',
            icon: Icons.chevron_right_rounded,
            iconAtEnd: true,
            compact: true,
            onPressed: () => context.open('/travel/trip?id=${trip.id}'),
          ),
        ] else
          AscentButton.secondary(
            key: const ValueKey('travel_plan_trip'),
            label: 'Plan a trip',
            icon: Icons.luggage_outlined,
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
            Icon(Icons.chevron_right_rounded, color: g.inkMuted),
          ],
        ),
      ),
    );
  }
}

/// One visit in a list: icon, name, area and when.
class VisitRowTile extends StatelessWidget {
  const VisitRowTile({super.key, required this.visit, this.trailing});
  final VisitRow visit;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final sub = [
      if (visit.area != null) visit.area!,
      humanWhen(visit.at),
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
          ],
        ),
      ),
    );
  }
}
