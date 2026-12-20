import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_draft.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import '../journey/trip_done.dart';
import 'date_panel.dart';
import 'plan_look.dart';
import 'search_screen.dart';

/// The trip coming together, then its cover. Facts appear as they arrive;
/// the trip is kept only when the person goes on.
class TripCoverScreen extends ConsumerStatefulWidget {
  const TripCoverScreen({super.key});
  @override
  ConsumerState<TripCoverScreen> createState() => _TripCoverScreenState();
}

class _TripCoverScreenState extends ConsumerState<TripCoverScreen> {
  bool _open = false, _keeping = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    // A slow source never holds the trip back for long.
    _wait = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => _open = true);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  Future<void> _keep(String next) async {
    if (_keeping) return;
    setState(() => _keeping = true);
    AscentHaptics.lightImpact();
    try {
      final id = await ref.read(tripDraftProvider.notifier).keep();
      if (!mounted) return;
      if (next == 'guide') {
        // No homework: the trip is saved, and the app asks about tickets and
        // a room when it is time.
        try {
          await ref.read(tripCheckServiceProvider).askWhenDue(id);
          await ref.read(travelAskAlertsProvider)();
        } catch (_) {
          // The trip is kept; the guide can still ask any time.
        }
        if (!mounted) return;
        openTripDone(context, id, TripDone.saved);
        return;
      }
      // The cover has done its job: back now goes to Travel, where the
      // trip is.
      context.go('/travel');
      context.open('/travel/plan/$next?id=$id');
    } catch (_) {
      if (!mounted) return;
      setState(() => _keeping = false);
      AscentSnackBar.error(
        context,
        message: 'The trip couldn’t be saved. Try again.',
      );
    }
  }

  Future<void> _dates(TripDraft d) async {
    final r = await pickTripDates(context, start: d.start, days: d.length);
    if (r != null) {
      ref.read(tripDraftProvider.notifier).setDates(r.start, r.days);
    }
  }

  Future<void> _from() async {
    final p = await Navigator.of(context).push<PlacePick>(
      MaterialPageRoute(
        builder: (_) => const TripSearchScreen(purpose: SearchFor.from),
      ),
    );
    if (p != null) await ref.read(tripDraftProvider.notifier).setFrom(p);
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(tripDraftProvider);
    if (d == null) {
      return TravelPage(
        title: 'Where to next?',
        lead: 'Type a place and your trip is put together here.',
        children: [
          TravelButton(
            'Type a place',
            onTap: () => context.open('/travel/plan'),
          ),
        ],
      );
    }
    final f = d.facts;
    if (d.busy && !_open && f.missed.isEmpty) return _Finding(draft: d);
    // From here on it stays the cover, also while dates are changed.
    if (!_open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _open = true);
      });
    }
    final temps = tempsOf(f);
    final offline = f.missed.length >= 3;
    return PhotoPage(
      photo: f.cover ?? d.to.photo,
      low: .55,
      children: [
        StationBoard(d.to.name, sub: d.to.about?.split(',').first),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            '${_words(d.length)} in ${d.to.name}',
            style: onPhotoTitle(context),
          ),
        ),
        if (f.story != null) ...[
          const SizedBox(height: 8),
          Text(
            f.story!,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: onPhotoBody(context),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Pill(
              key: const ValueKey('cover_dates'),
              icon: AppIcons.calendarMonth,
              label: '${planDay.format(d.start)} to ${planDay.format(d.end)}',
              onTap: () => _dates(d),
            ),
            _Pill(
              key: const ValueKey('cover_from'),
              icon: AppIcons.home,
              label: d.from == null
                  ? 'Where do you start from?'
                  : d.atHome
                  ? 'Your own town'
                  : 'From ${d.from!.name}',
              onTap: _from,
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Numbers([
          ('${d.length}', d.length == 1 ? 'day' : 'days'),
          if (f.places.isNotEmpty)
            ('${f.places.length}', f.places.length == 1 ? 'sight' : 'sights'),
          if (temps != null)
            (temps, f.lastYear ? 'this time last year' : 'day and night'),
        ]),
        if (offline || f.missed.isNotEmpty) ...[
          const SizedBox(height: 14),
          PhotoGlass(
            key: const ValueKey('cover_again'),
            onTap: () =>
                ref.read(tripDraftProvider.notifier).look(fresh: false),
            child: Row(
              children: [
                const Icon(
                  AppIcons.refresh,
                  color: TravelPalette.onPhoto,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    offline
                        ? 'No signal. You can still keep the trip. Tap to try again.'
                        : 'Couldn’t find the ${_missed(f.missed)}. Tap to try again.',
                    style: onPhotoSmall(context),
                  ),
                ),
              ],
            ),
          ),
        ] else if (d.busy) ...[
          const SizedBox(height: 14),
          Text(
            'Still finding a few things. They’ll fill in on their own.',
            style: onPhotoSmall(context),
          ),
        ],
        const SizedBox(height: 18),
        TravelButton(
          'Keep this trip',
          key: const ValueKey('cover_go'),
          look: TravelButtonLook.photo,
          busy: _keeping,
          onTap: () => _keep('guide'),
        ),
        Semantics(
          button: true,
          child: InkWell(
            key: const ValueKey('cover_change'),
            onTap: _keeping ? null : () => _keep('chat'),
            child: SizedBox(
              height: 50,
              child: Center(
                child: Text(
                  'Change something',
                  style: AscentTextStyles.label.copyWith(
                    color: TravelPalette.onPhoto,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(
          placeCredit,
          textAlign: TextAlign.center,
          style: onPhotoSmall(context).copyWith(fontSize: 12.5),
        ),
      ],
    );
  }

  static String _missed(Set<String> m) => [
    if (m.contains('way')) 'way there',
    if (m.contains('weather')) 'weather',
    if (m.contains('places')) 'places to see',
    if (m.contains('story')) 'photo and story',
  ].join(' or ');
}

String _words(int days) => switch (days) {
  1 => 'One day',
  2 => 'Two days',
  3 => 'Three days',
  4 => 'Four days',
  5 => 'Five days',
  6 => 'Six days',
  7 => 'A week',
  _ => '$days days',
};

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PhotoGlass(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 19, color: TravelPalette.onPhoto),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: AscentTextStyles.label.copyWith(
              color: TravelPalette.onPhoto,
              fontSize: 14.5,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Numbers extends StatelessWidget {
  const _Numbers(this.items);
  final List<(String, String)> items;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 26,
    runSpacing: 10,
    children: [
      for (final (n, what) in items)
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(n, style: onPhotoTitle(context, 25)),
              Text(what, style: onPhotoSmall(context)),
            ],
          ),
        ),
    ],
  );
}

/// What has been found so far, one line at a time.
class _Finding extends StatelessWidget {
  const _Finding({required this.draft});
  final TripDraft draft;

  @override
  Widget build(BuildContext context) {
    final f = draft.facts;
    final p = context.travel;
    final temps = tempsOf(f);
    final st = f.station, air = f.airport;
    final lines = <String?>[
      st != null
          ? '${st.name} is the nearest station, ${_away(st)}'
          : air != null
          ? '${air.name} has the nearest airport, ${_away(air)}'
          : null,
      f.drive == null
          ? null
          : '${f.drive!.km} km by road from ${draft.from?.name ?? 'home'}',
      temps == null
          ? null
          : f.lastYear
          ? '$temps this time last year, day and night'
          : '$temps, day and night',
      f.places.isEmpty ? null : '${f.places.length} places worth your time',
      f.places.isEmpty || f.weather.isEmpty
          ? null
          : '${_words(draft.length)}, in the best light',
    ];
    return Scaffold(
      backgroundColor: p.page,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PlacePhoto(f.cover ?? draft.to.photo, full: true),
                const PhotoShade(low: 1),
                SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: TravelRoundButton(
                        icon: AppIcons.arrowBack,
                        label: 'Back',
                        onPhoto: true,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 6,
            child: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.all(22),
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Putting your trip together',
                      style: travelTitle(context),
                    ),
                  ),
                  const SizedBox(height: 18),
                  for (final l in lines.whereType<String>())
                    _Arrive(
                      key: ValueKey(l),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 13),
                        child: Row(
                          children: [
                            const TravelTick(true),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(l, style: travelStrong(context)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      SizedBox.square(
                        dimension: 26,
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: p.leafInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Looking up ${draft.to.name}',
                          style: travelBody(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _away(HubStop h) =>
      h.road != null ? '${h.road!.km} km away' : 'about ${h.km} km away';
}

/// Rises in once.
class _Arrive extends StatelessWidget {
  const _Arrive({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          builder: (_, v, c) => Opacity(
            opacity: v,
            child: Transform.translate(
              offset: Offset(0, 14 * (1 - v)),
              child: c,
            ),
          ),
          child: child,
        );
}
