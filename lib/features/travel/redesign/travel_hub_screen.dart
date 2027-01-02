import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_scope_infer.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/motion/ascent_motion.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/skeleton_shimmer.dart';
import '../booking/add_booking_screen.dart';
import 'quick_outing_sheet.dart';
import 'travel_chrome.dart';
import 'travel_v4_widgets.dart';

/// Groups repeat visits with the same name & area (kept for test compatibility).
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

enum _HubTab { upcoming, past }

const _kQuickDestinations = [
  'Goa',
  'Jaipur',
  'Manali',
  'Bengaluru',
  'Bangkok',
  'Dubai',
  'London',
];

const _kFeaturedStyles = [
  TripPurpose.vacation,
  TripPurpose.work,
  TripPurpose.roadTrip,
  TripPurpose.wedding,
  TripPurpose.family,
  TripPurpose.event,
];

/// Pure Apple-white interactive Travel Hub (`/travel`):
/// - **0 trips:** Live route-arc boarding-pass studio with instant destination
///   preview, quick-pick global chips, trip-style selector & offline pillars.
/// - **1+ trips:** Quick stats strip, `Upcoming | Past`, featured Harbor Navy
///   `NEXT UP` boarding-pass hero, readiness bars & progressive search at 6+.
/// - Never auto-starts trips or forces `watchEnabled: true`.
class TravelHubScreen extends ConsumerStatefulWidget {
  const TravelHubScreen({super.key});

  @override
  ConsumerState<TravelHubScreen> createState() => _TravelHubScreenState();
}

class _TravelHubScreenState extends ConsumerState<TravelHubScreen> {
  final _starterCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  _HubTab _tab = _HubTab.upcoming;
  String _query = '';
  TripPurpose _selectedStyle = TripPurpose.vacation;

  @override
  void initState() {
    super.initState();
    _starterCtrl.addListener(_onDraftCityChanged);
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

  void _onDraftCityChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _starterCtrl.removeListener(_onDraftCityChanged);
    _starterCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _startNew([String? rawCity]) {
    final city = (rawCity ?? _starterCtrl.text).trim();
    AscentHaptics.lightImpact();
    _starterCtrl.clear();
    final params = <String>[
      if (city.isNotEmpty) 'city=${Uri.encodeComponent(city)}',
      'purpose=${_selectedStyle.name}',
    ];
    context.open('/travel/new?${params.join('&')}');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tripsAsync = ref.watch(tripsProvider);
    final trips = tripsAsync.value;
    if (trips == null) {
      return TravelPageShell(
        eyebrow: 'Ascent Travel',
        title: 'Travel',
        onBack: () => Navigator.of(context).canPop()
            ? context.pop()
            : context.go('/home'),
        body: tripsAsync.hasError
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load trips right now.',
                      style: AscentTextStyles.body.copyWith(color: t.label),
                    ),
                    const SizedBox(height: AppSpace.s12),
                    AscentButton.tonal(
                      label: 'Try again',
                      onPressed: () => ref.invalidate(tripsProvider),
                    ),
                  ],
                ),
              )
            : const ListSkeleton(),
      );
    }

    final now = DateTime.now();
    final upcoming = tripsInPlayCore(trips, now);
    final past = trips.where((tv) => !upcoming.contains(tv)).toList()
      ..sort(
        (a, b) => (b.trip.startDay ?? b.trip.createdAt).compareTo(
          a.trip.startDay ?? a.trip.createdAt,
        ),
      );
    final noTrips = upcoming.isEmpty && past.isEmpty;
    final showSearch = trips.length >= 6;

    bool matches(TripView tv) {
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      final it = ref.read(tripItineraryProvider(tv.id));
      return [
        tv.trip.name,
        it.purpose.label,
        it.startCity,
        it.onwardCity,
        ...it.stops,
      ].join(' ').toLowerCase().contains(q);
    }

    final shownUpcoming = upcoming.where(matches).toList()
      ..sort((a, b) {
        final aLive = isTripExplicitlyLive(
          a,
          ref.read(tripItineraryProvider(a.id)),
        );
        final bLive = isTripExplicitlyLive(
          b,
          ref.read(tripItineraryProvider(b.id)),
        );
        if (aLive != bLive) return aLive ? -1 : 1;
        return 0;
      });
    final liveCount = upcoming
        .where(
          (tv) =>
              isTripExplicitlyLive(tv, ref.read(tripItineraryProvider(tv.id))),
        )
        .length;
    final shownPast = past.where(matches).toList();

    final nextCountdown = upcoming.isEmpty
        ? '–'
        : (tripWhenShort(upcoming.first, now) ?? 'Flexible').replaceFirst(
            'In ',
            '',
          );

    return TravelPageShell(
      eyebrow: 'Ascent Travel',
      title: 'Travel',
      onBack: () =>
          Navigator.of(context).canPop() ? context.pop() : context.go('/home'),
      trailing: [
        IconButton(
          key: const ValueKey('travel_quick_outing_btn'),
          tooltip: 'Quick outing',
          onPressed: () => showQuickOutingSheet(context),
          icon: Icon(AppIcons.myLocation, color: t.action),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
        ),
        IconButton(
          tooltip: 'Saved places',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const _PlacesHistoryPage()),
          ),
          icon: Icon(AppIcons.place, color: t.labelSecondary),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
        ),
        if (!noTrips)
          IconButton.filled(
            key: const ValueKey('travel_new_trip_btn'),
            tooltip: 'Plan new trip',
            onPressed: () => _startNew(''),
            icon: const Icon(AppIcons.add, size: 20),
            style: IconButton.styleFrom(
              backgroundColor: t.action,
              foregroundColor: t.onAction,
              minimumSize: const Size(44, 44),
            ),
          ),
      ],
      body: noTrips
          ? SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(bottom: AppSpace.s24),
              child: _InteractiveStartStudio(
                controller: _starterCtrl,
                selectedStyle: _selectedStyle,
                onSelectStyle: (p) => setState(() => _selectedStyle = p),
                onPickCity: (c) {
                  _starterCtrl.text = c;
                  _starterCtrl.selection = TextSelection.fromPosition(
                    TextPosition(offset: c.length),
                  );
                  setState(() {});
                },
                onGo: _startNew,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpace.s6),
                // Clean editorial KPI strip with rolling tabular counters.
                AscentEntrance(
                  index: 0,
                  child: TravelWhiteCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s12,
                      vertical: AppSpace.s12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _HubStatNumeric(
                            value: liveCount > 0 ? liveCount : upcoming.length,
                            label: liveCount > 0 ? 'Live now' : 'Upcoming',
                          ),
                        ),
                        _StatDivider(),
                        Expanded(
                          child: _HubStat(
                            value: liveCount > 0 ? 'Active' : nextCountdown,
                            label: liveCount > 0 ? 'Status' : 'Next trip',
                          ),
                        ),
                        _StatDivider(),
                        Expanded(
                          child: _HubStatNumeric(
                            value: past.length,
                            label: 'Completed',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.s12),
                AscentSegmentedControl<_HubTab>(
                  selected: _tab,
                  onChanged: (next) {
                    AscentHaptics.selectionClick();
                    setState(() => _tab = next);
                  },
                  segments: [
                    AscentSegment(
                      value: _HubTab.upcoming,
                      label: 'Upcoming (${upcoming.length})',
                    ),
                    AscentSegment(
                      value: _HubTab.past,
                      label: 'Past (${past.length})',
                    ),
                  ],
                ),
                if (showSearch) ...[
                  const SizedBox(height: AppSpace.s12),
                  AppTextField(
                    controller: _searchCtrl,
                    hintText: 'Search trip or city',
                    prefixIcon: const Icon(AppIcons.search),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ],
                const SizedBox(height: AppSpace.s12),
                Expanded(
                  child: _tab == _HubTab.upcoming
                      ? shownUpcoming.isEmpty
                            ? SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                child: _InteractiveStartStudio(
                                  controller: _starterCtrl,
                                  selectedStyle: _selectedStyle,
                                  onSelectStyle: (p) =>
                                      setState(() => _selectedStyle = p),
                                  onPickCity: (c) {
                                    _starterCtrl.text = c;
                                    setState(() {});
                                  },
                                  onGo: _startNew,
                                  compact: true,
                                ),
                              )
                            : ListView.separated(
                                physics: const BouncingScrollPhysics(),
                                padding: const EdgeInsets.only(
                                  bottom: AppSpace.s24,
                                ),
                                itemCount: shownUpcoming.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: AppSpace.s10),
                                itemBuilder: (context, index) => AscentEntrance(
                                  index: index + 1,
                                  child: index == 0 && _query.isEmpty
                                      ? _FeaturedTripPass(
                                          trip: shownUpcoming[index],
                                        )
                                      : _TripRowCard(
                                          trip: shownUpcoming[index],
                                        ),
                                ),
                              )
                      : shownPast.isEmpty
                      ? Center(
                          child: TravelWhiteCard(
                            tinted: true,
                            padding: const EdgeInsets.all(AppSpace.s20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  AppIcons.ticket,
                                  color: t.labelTertiary,
                                  size: 28,
                                ),
                                const SizedBox(height: AppSpace.s8),
                                Text(
                                  _query.isEmpty
                                      ? 'Completed trips & recaps appear here.'
                                      : 'No matching past trips.',
                                  textAlign: TextAlign.center,
                                  style: AscentTextStyles.body.copyWith(
                                    color: t.labelSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: AppSpace.s24),
                          itemCount: shownPast.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpace.s8),
                          itemBuilder: (context, index) => AscentEntrance(
                            index: index + 1,
                            child: _TripRowCard(
                              trip: shownPast[index],
                              isPast: true,
                            ),
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}

class _HubStatNumeric extends StatelessWidget {
  const _HubStatNumeric({required this.value, required this.label});
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AscentRollingNumber(
          value: value,
          style: AscentTextStyles.value.copyWith(
            color: t.label,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            color: t.labelSecondary,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _HubStat extends StatelessWidget {
  const _HubStat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.tabular(AscentTextStyles.value).copyWith(
            color: t.action,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            color: t.labelSecondary,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 28, color: context.travel.line);
  }
}

/// Interactive, Apple-white first-trip studio that uses the entire viewport
/// with a live route-arc boarding pass preview, quick global picks, trip style
/// selector, and offline capability highlights — zero dead space!
class _InteractiveStartStudio extends StatelessWidget {
  const _InteractiveStartStudio({
    required this.controller,
    required this.selectedStyle,
    required this.onSelectStyle,
    required this.onPickCity,
    required this.onGo,
    this.compact = false,
  });

  final TextEditingController controller;
  final TripPurpose selectedStyle;
  final ValueChanged<TripPurpose> onSelectStyle;
  final ValueChanged<String> onPickCity;
  final ValueChanged<String> onGo;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final city = controller.text.trim();
    final scope = city.isEmpty ? null : inferScopeFromPlace(city);
    final scopeLabel = scope == TripScope.international
        ? 'International'
        : scope == TripScope.domestic
        ? 'Domestic'
        : 'Auto-detects region';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.s8),
        // Live updating Harbor Navy Boarding Pass preview.
        AscentEntrance(
          index: 0,
          child: TravelHeroCard(
            padding: const EdgeInsets.all(AppSpace.s18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    TravelHeroPill(
                      label: selectedStyle.label,
                      icon: tripPurposeIcon(selectedStyle),
                    ),
                    const SizedBox(width: AppSpace.s6),
                    Flexible(child: TravelHeroPill(label: scopeLabel)),
                  ],
                ),
                const SizedBox(height: AppSpace.s16),
                TravelRouteArc(
                  fromLabel: 'Home',
                  toLabel: city.isEmpty ? 'Destination' : city,
                  progress: city.isEmpty ? 0.36 : 0.62,
                ),
                const SizedBox(height: AppSpace.s14),
                const TravelTicketDivider(),
                const SizedBox(height: AppSpace.s6),
                Row(
                  children: [
                    Icon(AppIcons.shield, size: 14, color: tr.heroMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Offline tickets · Vault-locked IDs · Smart alerts',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: tr.heroMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s20),

        AscentEntrance(
          index: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Where are you going?',
                style: AscentTextStyles.greeting.copyWith(
                  color: t.label,
                  fontSize: 28,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Pick a city or type your own to build a live offline trip pass.',
                style: AscentTextStyles.body.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: AppSpace.s14),
              AppTextField(
                key: const ValueKey('travel_destination_input'),
                controller: controller,
                hintText: 'e.g. Goa, Tokyo, Jaipur, London',
                prefixIcon: Icon(AppIcons.mapPin, color: t.action),
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.go,
                onSubmitted: onGo,
              ),
              const SizedBox(height: AppSpace.s10),
              AscentButton.primary(
                key: const ValueKey('travel_start_plan_btn'),
                label: city.isEmpty ? 'Start planning' : 'Plan $city',
                onPressed: () => onGo(city),
              ),
              const SizedBox(height: AppSpace.s10),
              // Sleek secondary import card instead of stacked twin buttons.
              TravelWhiteCard(
                key: const ValueKey('travel_auto_from_ticket_btn'),
                tinted: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s12,
                  vertical: AppSpace.s10,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AddBookingScreen(),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: t.actionTint,
                        borderRadius: AppGeometry.roundedr10,
                      ),
                      child: Icon(AppIcons.ticket, size: 17, color: t.action),
                    ),
                    const SizedBox(width: AppSpace.s10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Already booked? Drop PDF / SMS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'Builds your trip automatically on-device',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      AppIcons.chevronRight,
                      size: 18,
                      color: t.labelTertiary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s18),

        // Live typeahead destination suggestions appear ONLY while typing (zero chip wall!).
        if (city.isNotEmpty)
          Builder(
            builder: (_) {
              final q = city.toLowerCase();
              final matches = _kQuickDestinations
                  .where(
                    (d) => d.toLowerCase().contains(q) && d.toLowerCase() != q,
                  )
                  .take(4)
                  .toList();
              if (matches.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.s14),
                child: TravelWhiteCard(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < matches.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: tr.line),
                        InkWell(
                          onTap: () => onPickCity(matches[i]),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.s14,
                              vertical: AppSpace.s10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  AppIcons.mapPin,
                                  size: 16,
                                  color: t.action,
                                ),
                                const SizedBox(width: AppSpace.s10),
                                Expanded(
                                  child: Text(
                                    matches[i],
                                    style: AscentTextStyles.row.copyWith(
                                      color: t.label,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Icon(
                                  AppIcons.chevronRight,
                                  size: 16,
                                  color: t.labelTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),

        if (!compact) ...[
          AscentEntrance(
            index: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Clean single-line selector row instead of a 6-chip wall.
                TravelWhiteCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s14,
                    vertical: AppSpace.s12,
                  ),
                  onTap: () async {
                    final picked = await showAscentActionMenu<TripPurpose>(
                      context: context,
                      title: 'Trip style',
                      actions: [
                        for (final style in _kFeaturedStyles)
                          AscentAction(
                            style,
                            style.label,
                            tripPurposeIcon(style),
                          ),
                      ],
                    );
                    if (picked != null) onSelectStyle(picked);
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: t.actionTint,
                          borderRadius: AppGeometry.roundedr10,
                        ),
                        child: Icon(
                          tripPurposeIcon(selectedStyle),
                          size: 17,
                          color: t.action,
                        ),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Trip style',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              selectedStyle.label,
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        AppIcons.expandMore,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.s20),
                Row(
                  children: [
                    Expanded(
                      child: _PillarTile(
                        icon: AppIcons.filePdf,
                        title: 'Offline PDFs',
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    Expanded(
                      child: _PillarTile(
                        icon: AppIcons.lock,
                        title: 'Locked IDs',
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    Expanded(
                      child: _PillarTile(
                        icon: AppIcons.checklist,
                        title: 'Smart alerts',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PillarTile extends StatelessWidget {
  const _PillarTile({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s4,
        vertical: AppSpace.s8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: t.actionTint,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 16, color: t.action),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AscentTextStyles.meta.copyWith(
              color: t.labelSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Featured Harbor Navy boarding-pass card for the next upcoming trip.
class _FeaturedTripPass extends ConsumerWidget {
  const _FeaturedTripPass({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = context.travel;
    final it = ref.watch(tripItineraryProvider(trip.id));
    final bookings = ref.watch(tripBookingsProvider(trip.id)).value ?? const [];
    final now = DateTime.now();
    final dates = tripDisplayDates(trip, bookings);
    final summary = computeTripPendingSummary(
      trip: trip,
      it: it,
      bookings: bookings,
      now: now,
    );
    final live = isTripExplicitlyLive(trip, it);
    final dest = it.stops.isNotEmpty ? it.stops.first : trip.trip.name;
    final fromLabel = it.startCity.trim().isEmpty
        ? 'Home'
        : it.startCity.trim();
    final totalSlots = summary.bookingsTotal + summary.docsTotal;
    final doneSlots = summary.bookingsDone + summary.docsReady;
    final progress = totalSlots == 0 ? 1.0 : doneSlots / totalSlots;
    final countdown = live
        ? 'Live now'
        : (tripWhenShort(trip, now) ?? 'Planned');
    final split = splitTripBookings(bookings);
    final journey = computeLiveJourneyStatus(
      trip: trip,
      it: it,
      bookings: bookings,
      now: now,
    );

    return TravelHeroCard(
      onTap: () => context.open('/travel/trip?id=${trip.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TravelHeroPill(
                label: it.purpose.label,
                icon: tripPurposeIcon(it.purpose),
              ),
              const SizedBox(width: AppSpace.s6),
              Flexible(
                child: TravelHeroPill(label: countdown, live: live),
              ),
              const Spacer(),
              Icon(AppIcons.chevronRight, color: tr.heroMuted, size: 20),
            ],
          ),
          const SizedBox(height: AppSpace.s14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trip.trip.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.greeting.copyWith(
                        color: tr.heroInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        dates.primary,
                        if (dates.transitNote != null) dates.transitNote!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: tr.heroMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.s12),
              TripReadinessRing(ratio: progress, size: 48, strokeWidth: 4.5),
            ],
          ),
          const SizedBox(height: AppSpace.s14),
          TravelRouteArc(
            fromLabel: fromLabel,
            fromCode: (split.arrive?.row.fromPlace?.trim().length == 3)
                ? split.arrive!.row.fromPlace!.trim().toUpperCase()
                : TravelRouteArc.deriveCode(fromLabel),
            toLabel: it.onwardCity.trim().isNotEmpty ? it.onwardCity : dest,
            toCode: (split.arrive?.row.toPlace?.trim().length == 3)
                ? split.arrive!.row.toPlace!.trim().toUpperCase()
                : null,
            progress: journey?.progress ?? (live ? 0.56 : 0.34),
            live: journey?.isLive ?? live,
          ),
          if (journey != null) ...[
            const SizedBox(height: AppSpace.s12),
            LiveJourneyStrip(status: journey),
          ],
          const SizedBox(height: AppSpace.s12),
          const TravelTicketDivider(),
          const SizedBox(height: AppSpace.s6),
          Row(
            children: [
              Expanded(
                child: TravelMiniProgress(
                  value: progress,
                  color: tr.heroInk,
                  trackColor: tr.heroInk.withValues(alpha: 0.2),
                  height: 5,
                ),
              ),
              const SizedBox(width: AppSpace.s10),
              Text(
                summary.allClear
                    ? 'Ready'
                    : '${summary.bookingsDone}/${summary.bookingsTotal} booked',
                style: AscentTextStyles.meta.copyWith(
                  color: tr.heroInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TripRowCard extends ConsumerWidget {
  const _TripRowCard({required this.trip, this.isPast = false});

  final TripView trip;
  final bool isPast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final it = ref.watch(tripItineraryProvider(trip.id));
    final bookings = ref.watch(tripBookingsProvider(trip.id)).value ?? const [];
    final dates = tripDisplayDates(trip, bookings);
    final summary = computeTripPendingSummary(
      trip: trip,
      it: it,
      bookings: bookings,
      now: DateTime.now(),
    );
    final live = isTripExplicitlyLive(trip, it);
    final route = tripRouteSummary(it);
    final isQuickOuting =
        it.skippedSteps.contains('arrive') &&
        it.skippedSteps.contains('stay') &&
        it.skippedSteps.contains('depart');

    final trips = ref.watch(tripsProvider).value ?? const [];
    final overlapName = isPast
        ? null
        : () {
            final s1 = trip.trip.startDay;
            final e1 = trip.trip.endDay ?? s1;
            if (s1 == null || e1 == null) return null;
            for (final other in trips) {
              if (other.id == trip.id || other.ended) continue;
              final s2 = other.trip.startDay;
              final e2 = other.trip.endDay ?? s2;
              if (s2 == null || e2 == null) continue;
              if (!s1.isAfter(e2) && !e1.isBefore(s2)) return other.trip.name;
            }
            return null;
          }();

    final statusLabel = it.isDraft
        ? 'Resume setup'
        : isPast
        ? 'Past'
        : live
        ? 'Live'
        : summary.allClear
        ? 'Ready'
        : '${summary.totalPending} left';
    final statusTone = it.isDraft
        ? TravelTagTone.accent
        : isPast
        ? TravelTagTone.neutral
        : live || summary.allClear
        ? TravelTagTone.success
        : TravelTagTone.warning;

    return TravelWhiteCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      borderColor: live ? t.success.withValues(alpha: 0.55) : null,
      onTap: () => context.open(
        it.isDraft
            ? '/travel/new?id=${trip.id}&step=summary'
            : isPast
            ? '/travel/recap?id=${trip.id}'
            : '/travel/trip?id=${trip.id}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: live
                      ? t.success.withValues(alpha: 0.14)
                      : t.actionTint,
                  borderRadius: AppGeometry.roundedr10,
                ),
                child: Icon(
                  live
                      ? AppIcons.myLocation
                      : isQuickOuting
                      ? AppIcons.taxi
                      : tripPurposeIcon(it.purpose),
                  size: 18,
                  color: live ? t.success : t.action,
                ),
              ),
              const SizedBox(width: AppSpace.s10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trip.trip.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                      ),
                    ),
                    Text(
                      [dates.primary, if (route.isNotEmpty) route].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.s6),
              TravelTag(label: statusLabel, tone: statusTone),
            ],
          ),
          if (overlapName != null) ...[
            const SizedBox(height: AppSpace.s8),
            Row(
              children: [
                Icon(AppIcons.warningAmber, size: 14, color: t.warning),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Dates overlap "$overlapName"',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.warning,
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (!isPast) ...[
            const SizedBox(height: AppSpace.s10),
            TravelMiniProgress(
              value: summary.bookingsTotal == 0
                  ? 1
                  : summary.bookingsDone / summary.bookingsTotal,
              color: summary.allClear ? t.success : t.action,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlacesHistoryPage extends ConsumerWidget {
  const _PlacesHistoryPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final visits = ref.watch(recentVisitsProvider).value ?? const [];
    final groups = groupRepeatVisits(visits);

    return TravelPageShell(
      eyebrow: 'Ascent Travel',
      title: 'Places',
      body: groups.isEmpty
          ? Center(
              child: TravelWhiteCard(
                tinted: true,
                padding: const EdgeInsets.all(AppSpace.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.place, color: t.action, size: 32),
                    const SizedBox(height: AppSpace.s10),
                    Text(
                      'Your visited places',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Places you log during live trips are collected here automatically.',
                      textAlign: TextAlign.center,
                      style: AscentTextStyles.body.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s8),
              itemCount: groups.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpace.s8),
              itemBuilder: (_, i) {
                final g = groups[i];
                final first = g.first;
                return TravelWhiteCard(
                  padding: const EdgeInsets.all(AppSpace.s12),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: t.actionTint,
                          borderRadius: AppGeometry.roundedr10,
                        ),
                        child: Icon(AppIcons.place, color: t.action, size: 18),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              first.name,
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                            if ((first.area ?? '').trim().isNotEmpty)
                              Text(
                                first.area!.trim(),
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      TravelTag(
                        label: '${g.length}×',
                        tone: TravelTagTone.neutral,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
