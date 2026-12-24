import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/day_planner.dart';
import '../../../core/travel/trip_draft.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../booking/booking_words.dart';
import '../booking/travel_look.dart';
import '../v2/place_info_screen.dart';
import 'date_panel.dart';
import 'plan_look.dart';
import 'plan_steps.dart';

/// The trip one day at a time: the sun's arc, each stop with its time, and
/// what lies between. Hold and drag to change the order.
class DaysScreen extends ConsumerStatefulWidget {
  const DaysScreen({super.key, required this.id, this.day});
  final String id;

  /// Opens on this day of the trip (0 is the first).
  final int? day;
  @override
  ConsumerState<DaysScreen> createState() => _DaysScreenState();
}

class _DaysScreenState extends ConsumerState<DaysScreen> {
  int? _at;

  int _first(TripPlan p) {
    final now = DateTime.now();
    final today = p.days.indexWhere(
      (d) => d.year == now.year && d.month == now.month && d.day == now.day,
    );
    if (today >= 0) return today;
    final busy = p.days.indexWhere((d) => p.on(d).isNotEmpty);
    return busy < 0 ? 0 : busy;
  }

  Future<void> _stopMenu(TripPlan p, TripStopRow s) async {
    final i = _at!;
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: s.name,
      actions: [
        const AscentAction(
          'wiki',
          'About & distance (Wiki)',
          AppIcons.description,
        ),
        const AscentAction('open', 'See the place', AppIcons.place),
        for (final (n, d) in p.days.indexed)
          if (n != i || s.day == null)
            AscentAction(
              'day$n',
              'Move to ${planDay.format(d)}',
              AppIcons.calendarMonth,
            ),
        const AscentAction('out', 'Leave it out', AppIcons.removeCircleOutline),
      ],
    );
    if (pick == null || !mounted) return;
    final plans = ref.read(tripPlanServiceProvider);
    if (pick == 'wiki') {
      final stay = roomOf(p.bookings);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaceInfoScreen(
            name: s.name,
            city: p.trip.trip.name,
            about: s.about,
            lat: s.lat,
            lon: s.lon,
            anchorName: stay?.row.title,
            anchorLat: stay?.row.lat,
            anchorLon: stay?.row.lon,
          ),
        ),
      );
      return;
    }
    if (pick == 'open') {
      _open(p, s.name);
    } else if (pick == 'out') {
      AscentHaptics.lightImpact();
      await plans.bookings.removeStop(s.id);
      final day = s.day;
      final rest = day == null
          ? const <TripStopRow>[]
          : p.on(day).where((x) => x.id != s.id).toList();
      // Only this day's times close up; the rest stays as arranged.
      if (rest.isNotEmpty) {
        await plans.move(p.id, rest.first.id, day: day, index: 0);
      }
    } else {
      AscentHaptics.lightImpact();
      final n = int.parse(pick.substring(3));
      await plans.move(p.id, s.id, day: p.days[n]);
      if (mounted) setState(() => _at = n);
    }
  }

  void _open(TripPlan p, String name) => context.open(
    '/travel/plan/place?id=${p.id}&name=${Uri.encodeComponent(name)}',
  );

  Future<void> _dates(TripPlan p) async {
    final r = await pickTripDates(context, start: p.start, days: p.dayCount);
    if (r == null) return;
    await ref.read(tripPlanServiceProvider).setDates(p.id, r.start, r.days);
    if (mounted) setState(() => _at = null);
  }

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      final c = context.travel;
      final at = (_at ??= widget.day ?? _first(p)).clamp(0, p.dayCount - 1);
      final day = p.days[at];
      final stops = p.on(day);
      final times = TripPlanService.timesFor(p, day);
      final window = TripPlanService.windows(p)[at];
      final w = p.facts.on(day);
      final booked = [
        for (final b in p.bookings)
          if (!b.cancelled && DateUtils.isSameDay(b.row.startAt, day)) b,
      ];
      ref.watch(tripDraftProvider);
      final finding = ref.read(tripDraftProvider.notifier).finding(p.id);
      final late = times.where((t) => t.late).toList();
      return TravelBars(
        child: Scaffold(
          backgroundColor: c.page,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      TravelRoundButton(
                        icon: AppIcons.arrowBack,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const Spacer(),
                      TravelRoundButton(
                        icon: AppIcons.calendarMonth,
                        label: 'Change dates',
                        onTap: () => _dates(p),
                      ),
                      TravelRoundButton(
                        icon: AppIcons.forum,
                        label: 'Ask or change anything',
                        onTap: () =>
                            context.open('/travel/plan/chat?id=${p.id}'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    physics: const BouncingScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.s20,
                        ),
                        sliver: SliverList.list(
                          children: [
                            Text(_title(p, at), style: travelTitle(context)),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: MediaQuery.textScalerOf(
                                context,
                              ).scale(44).clamp(44, 70),
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: p.dayCount,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (_, i) => TravelChip(
                                  '${_short[p.days[i].weekday - 1]} ${p.days[i].day}',
                                  key: ValueKey('day_$i'),
                                  on: i == at,
                                  onTap: () {
                                    AscentHaptics.selectionClick();
                                    setState(() => _at = i);
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (w?.sunrise != null && w?.sunset != null)
                              _Sun(weather: w!, lastYear: p.facts.lastYear),
                            for (final b in booked)
                              TravelRow(
                                leading: TravelIcon(
                                  bookingIcon(b.kind),
                                  tone: bookingTone(b.kind),
                                ),
                                label: bookingTime(b.row.startAt, b.kind),
                                title: b.headline,
                                end: const TravelArrow(),
                                onTap: () =>
                                    context.open('/travel/booking?id=${b.id}'),
                              ),
                            const SizedBox(height: 10),
                            if (late.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: TravelNote(
                                  tone: TravelTone.clay,
                                  child: Text(
                                    '${late.map((t) => t.place.name).join(' and ')} ${late.length == 1 ? 'runs' : 'run'} past ${window.to < 17 * 60 ? 'the time to leave' : 'sunset'}. Move ${late.length == 1 ? 'it' : 'them'} up, or to another day.',
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (times.isEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpace.s20,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: TravelNote(
                              tone: TravelTone.sky,
                              child: Text(
                                p.stops.isEmpty && finding
                                    ? 'Finding places. They’ll fill in on their own.'
                                    : window.usable
                                    ? 'A free day. Add a place, or keep it empty.'
                                    : at == 0
                                    ? 'This day goes in getting there.'
                                    : 'This day goes in getting home.',
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpace.s20,
                          ),
                          sliver: SliverReorderableList(
                            itemCount: times.length,
                            onReorderItem: (from, to) {
                              AscentHaptics.lightImpact();
                              ref
                                  .read(tripPlanServiceProvider)
                                  .move(
                                    p.id,
                                    stops[from].id,
                                    day: day,
                                    index: to,
                                  );
                            },
                            onReorderStart: (_) => AscentHaptics.mediumImpact(),
                            proxyDecorator: (child, _, _) => Material(
                              color: c.card,
                              elevation: 6,
                              borderRadius: BorderRadius.circular(20),
                              child: child,
                            ),
                            itemBuilder: (context, i) =>
                                ReorderableDelayedDragStartListener(
                                  key: ValueKey(stops[i].id),
                                  index: i,
                                  child: _Stop(
                                    time: times[i],
                                    pace: p.pace,
                                    first: i == 0,
                                    onOpen: () => _open(p, stops[i].name),
                                    onMore: () => _stopMenu(p, stops[i]),
                                  ),
                                ),
                          ),
                        ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.s20,
                          AppSpace.s12,
                          AppSpace.s20,
                          AppSpace.s24,
                        ),
                        sliver: SliverList.list(
                          children: [
                            if (times.isNotEmpty)
                              Text(
                                'Hold and drag a stop to move it. Times shift on their own.',
                                style: travelSmall(context),
                              ),
                            if (p.unplaced.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              Text(
                                'Didn’t fit yet',
                                style: travelHead(context),
                              ),
                              for (final s in p.unplaced)
                                TravelRow(
                                  key: ValueKey('loose_${s.id}'),
                                  leading: PhotoThumb(s.photo, size: 48),
                                  title: s.name,
                                  sub: 'Tap to put it on a day',
                                  end: const TravelArrow(),
                                  onTap: () => _stopMenu(p, s),
                                ),
                            ],
                            const SizedBox(height: 12),
                            WayAndStayRows(plan: p),
                            TravelRow(
                              key: const ValueKey('days_add'),
                              line: false,
                              leading: const TravelIcon(
                                AppIcons.add,
                                tone: TravelTone.honey,
                              ),
                              label: 'Seeing',
                              title: countOf(p.stops.length, 'place', 'places'),
                              sub: 'Add more, or leave some out',
                              end: const TravelArrow(),
                              onTap: () => context.open(
                                '/travel/plan/places?id=${p.id}&back=1',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: TravelButtons([
                    TravelButton(
                      'See my ticket',
                      key: const ValueKey('days_ticket'),
                      look: TravelButtonLook.honey,
                      onTap: () =>
                          context.open('/travel/plan/ticket?id=${p.id}'),
                    ),
                    TravelButton(
                      'Done',
                      key: const ValueKey('days_done'),
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  static const _short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _long = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];

  static String _title(TripPlan p, int at) {
    final d = p.days[at];
    final name = _long[d.weekday - 1];
    final on = p.on(d);
    if (on.isEmpty) return name;
    final t = on.map((s) => '${s.name} ${s.about ?? ''}'.toLowerCase());
    for (final (k, what) in const [
      ('falls', 'the waterfall day'),
      ('beach', 'the beach day'),
      ('temple|mandir', 'the temple day'),
      ('fort|palace|mahal', 'forts and palaces'),
      ('monaster|gompa', 'the monastery day'),
      ('museum', 'the museum day'),
    ]) {
      // More than half the day is that kind.
      if (t.where((x) => RegExp(k).hasMatch(x)).length * 2 > on.length) {
        return '$name, $what';
      }
    }
    return '$name, ${countOf(on.length, 'stop')}';
  }
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.time,
    required this.pace,
    required this.first,
    required this.onOpen,
    required this.onMore,
  });
  final TimedStop time;
  final TripPace pace;
  final bool first;
  final VoidCallback onOpen, onMore;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final between = [
      if (time.lunchBefore)
        pace == TripPace.slow ? 'Lunch, then an easy hour' : 'Lunch',
      if (time.travel <= 20 && time.travel > 0 && !first)
        '${time.travel} min away'
      else if (time.travel > 0)
        '${spell(time.travel)} on the road',
    ].join(', then ');
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (between.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 27),
              padding: const EdgeInsets.fromLTRB(18, 6, 0, 6),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: p.line, width: 3)),
              ),
              child: Text(between, style: travelSmall(context)),
            ),
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  PhotoThumb(time.place.photo),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${clock(time.start)} to ${clock(time.end)}',
                          style: travelSmall(
                            context,
                          ).copyWith(color: time.late ? p.clay : p.soft),
                        ),
                        Text(
                          time.place.name,
                          style: travelHead(context, size: 18),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Move or leave out ${time.place.name}',
                    onPressed: onMore,
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    icon: Icon(AppIcons.moreHoriz, color: p.soft, size: 22),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The day's sun from rise to set, with its weather.
class _Sun extends StatelessWidget {
  const _Sun({required this.weather, required this.lastYear});
  final DayWeather weather;
  final bool lastYear;

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final rain = w.rain >= 1;
    return MergeSemantics(
      child: Column(
        children: [
          SizedBox(
            height: 46,
            width: double.infinity,
            child: CustomPaint(
              painter: _Arc(
                context.travel.honey,
                rain ? context.travel.river : null,
                sunAt(w, DateTime.now()),
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              children: [
                Text(
                  'Sunrise ${clock(w.sunrise!)}',
                  style: travelSmall(context),
                ),
                Text(
                  '${w.high}° / ${w.low}°${rain ? ', rain' : ''}${lastYear ? ' last year' : ''}',
                  style: travelSmall(
                    context,
                  ).copyWith(color: rain ? context.travel.skyInk : null),
                ),
                Text('Sunset ${clock(w.sunset!)}', style: travelSmall(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How far across the sky the sun is. Null before sunrise and after sunset
/// today; on any other day, a pleasant mid-morning.
double? sunAt(DayWeather w, DateTime now) {
  if (!DateUtils.isSameDay(w.day, now)) return .3;
  final t =
      (now.hour * 60 + now.minute - w.sunrise!) / (w.sunset! - w.sunrise!);
  return t < 0 || t > 1 ? null : t;
}

class _Arc extends CustomPainter {
  const _Arc(this.sun, this.rain, this.at);
  final double? at;
  final Color sun;
  final Color? rain;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(6, size.height - 3)
      ..quadraticBezierTo(
        size.width / 2,
        -size.height * .62,
        size.width - 6,
        size.height - 3,
      );
    final ink = Paint()..color = sun;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 11) {
        final t = m.getTangentForOffset(d);
        if (t != null) canvas.drawCircle(t.position, 2.1, ink);
      }
      final s = m.getTangentForOffset(m.length * (at ?? .3))!.position;
      if (at != null) canvas.drawCircle(s, 9, ink);
      if (rain != null) {
        final drop = Paint()
          ..color = rain!
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 3; i++) {
          final x = s.dx - 8 + i * 8;
          canvas.drawLine(
            Offset(x, s.dy + 14),
            Offset(x - 2, s.dy + math.min(20, size.height - s.dy)),
            drop,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Arc o) => o.sun != sun || o.rain != rain || o.at != at;
}
