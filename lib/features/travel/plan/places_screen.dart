import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/day_planner.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_scout.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/bookings_screen.dart' show openMaps;
import '../booking/travel_look.dart';
import 'plan_look.dart';
import 'plan_steps.dart';

/// Every sight along one winding road. Tap a photo to keep or leave it;
/// tap its name to read about it.
class PlacesScreen extends ConsumerStatefulWidget {
  const PlacesScreen({super.key, required this.id, this.back = false});
  final String id;

  /// Opened from the days, so finishing goes back to them.
  final bool back;
  @override
  ConsumerState<PlacesScreen> createState() => _PlacesScreenState();
}

class _PlacesScreenState extends ConsumerState<PlacesScreen> {
  Set<String>? _keep;
  bool _all = false, _saving = false, _looking = false;

  Future<void> _done(TripPlan p, List<NearbyPlace> list) async {
    setState(() => _saving = true);
    await ref.read(tripPlanServiceProvider).choose(p.id, [
      for (final x in list)
        if (_keep!.contains(x.name)) x,
    ]);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _keep = null;
    });
    if (widget.back) {
      Navigator.of(context).pop();
    } else {
      context.open('/travel/plan/days?id=${p.id}');
    }
  }

  Future<void> _again(TripPlan p) async {
    setState(() => _looking = true);
    final plans = ref.read(tripPlanServiceProvider);
    await for (final f
        in ref
            .read(tripScoutProvider)
            .scout(
              planPlace(p),
              from: null,
              start: p.start,
              days: p.dayCount,
              known: p.facts,
            )) {
      if (f.places.isNotEmpty && p.facts.places.isEmpty) {
        await plans.setFacts(p.id, f);
      }
    }
    await plans.suggestStops(p.id, fresh: true);
    if (mounted) {
      setState(() {
        _looking = false;
        _keep = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      final known = {for (final x in p.facts.places) x.name};
      final list = [
        // Ones added by name that the finder didn't know come first.
        for (final s in p.stops)
          if (!known.contains(s.name) && s.lat != null)
            NearbyPlace(
              name: s.name,
              about: s.about,
              photo: s.photo,
              lat: s.lat!,
              lon: s.lon!,
              meters: 0,
            ),
        ...p.facts.places,
      ];
      final keep = _keep ??= {for (final s in p.stops) s.name};
      // Chosen ones first, in the finder's order, then a few more.
      final order = [
        ...list.where((x) => p.stops.any((s) => s.name == x.name)),
        ...list.where((x) => !p.stops.any((s) => s.name == x.name)),
      ];
      final few = p.stops.length + 4;
      final shown = _all ? order : order.take(few).toList();
      return TravelPage(
        title: 'Follow the road',
        lead: 'Tap a photo to keep or leave it. Your days change with it.',
        footer: list.isEmpty
            ? null
            : TravelButton(
                keep.isEmpty
                    ? 'Keep my days free'
                    : 'Plan ${keep.length == 1 ? 'this place' : 'these ${keep.length} places'}',
                key: const ValueKey('places_done'),
                busy: _saving,
                onTap: () => _done(p, list),
              ),
        children: [
          if (list.isEmpty) ...[
            TravelNote(
              tone: TravelTone.honey,
              child: Text(
                _looking
                    ? 'Looking around ${p.row.place}…'
                    : 'I don’t have the sights of ${p.row.place} yet. They come once you’re online.',
              ),
            ),
            const SizedBox(height: 12),
            TravelButton(
              'Look again',
              key: const ValueKey('places_again'),
              busy: _looking,
              onTap: () => _again(p),
            ),
          ],
          for (final (i, x) in shown.indexed)
            _Bend(
              key: ValueKey('sight_$i'),
              place: x,
              right: i.isOdd,
              last: i == shown.length - 1,
              on: keep.contains(x.name),
              onKeep: () {
                AscentHaptics.selectionClick();
                setState(
                  () => keep.contains(x.name)
                      ? keep.remove(x.name)
                      : keep.add(x.name),
                );
              },
              onOpen: () => context.open(
                '/travel/plan/place?id=${p.id}&name=${Uri.encodeComponent(x.name)}',
              ),
            ),
          if (!_all && order.length > few)
            Center(
              child: TravelChip(
                'Show ${order.length - few} more',
                key: const ValueKey('places_more'),
                onTap: () => setState(() => _all = true),
              ),
            ),
          if (list.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              placeCredit,
              textAlign: TextAlign.center,
              style: travelSmall(context),
            ),
          ],
        ],
      );
    },
  );
}

/// One stop on the road: photo on one side, words on the other, the road
/// curving across to the next.
class _Bend extends StatelessWidget {
  const _Bend({
    super.key,
    required this.place,
    required this.right,
    required this.last,
    required this.on,
    required this.onKeep,
    required this.onOpen,
  });
  final NearbyPlace place;
  final bool right, last, on;
  final VoidCallback onKeep, onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final narrow =
        MediaQuery.textScalerOf(context).scale(1) > 1.35 ||
        MediaQuery.sizeOf(context).width < 350;
    final side = narrow ? 96.0 : 128.0;
    final photo = Semantics(
      button: true,
      selected: on,
      label: on ? 'Leave ${place.name} out' : 'Keep ${place.name}',
      child: GestureDetector(
        onTap: onKeep,
        // The road passes behind, so a faded photo still needs a ground.
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.page,
            borderRadius: BorderRadius.circular(side * .3),
          ),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: on ? 1 : .5,
            child: SizedBox.square(
              dimension: side,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(side * .3),
                    child: PlacePhoto(place.photo),
                  ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: TravelTick(on),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final words = InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onOpen,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.all(6),
        // Sits on the road, so it carries its own page colour.
        color: p.page.withValues(alpha: .82),
        child: Column(
          crossAxisAlignment: right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              place.name,
              textAlign: right ? TextAlign.right : TextAlign.left,
              style: travelHead(context, size: 18),
            ),
            if (place.about != null)
              Text(
                place.about!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: right ? TextAlign.right : TextAlign.left,
                style: travelSmall(context),
              ),
            if (place.meters > 400)
              Text(
                '${place.away} away',
                style: travelSmall(context).copyWith(color: p.skyInk),
              ),
          ],
        ),
      ),
    );
    return CustomPaint(
      painter: _RoadBend(
        road: p.line,
        dash: p.page,
        right: right,
        last: last,
        side: side,
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Row(
          children: right
              ? [Expanded(child: words), const SizedBox(width: 14), photo]
              : [photo, const SizedBox(width: 14), Expanded(child: words)],
        ),
      ),
    );
  }
}

class _RoadBend extends CustomPainter {
  const _RoadBend({
    required this.road,
    required this.dash,
    required this.right,
    required this.last,
    required this.side,
  });
  final Color road, dash;
  final bool right, last;
  final double side;

  @override
  void paint(Canvas canvas, Size size) {
    if (last) return;
    final a = right ? size.width - side / 2 : side / 2;
    final b = size.width - a;
    final y = (size.height - 22) / 2, next = size.height + y;
    final path = Path()
      ..moveTo(a, y)
      ..cubicTo(a, y + size.height * .62, b, next - size.height * .62, b, next);
    canvas.drawPath(
      path,
      Paint()
        ..color = road
        ..style = PaintingStyle.stroke
        ..strokeWidth = 16
        ..strokeCap = StrokeCap.round,
    );
    final ink = Paint()
      ..color = dash
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 21) {
        canvas.drawPath(m.extractPath(d, d + 9), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_RoadBend o) =>
      o.road != road || o.dash != dash || o.last != last || o.side != side;
}

// ── One place ─────────────────────────────────────────────────────────────

class PlaceScreen extends ConsumerWidget {
  const PlaceScreen({super.key, required this.id, required this.name});
  final String id, name;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlanBuilder(
    id: id,
    builder: (context, p) {
      final stop = p.stops.where((s) => s.name == name).firstOrNull;
      final x =
          p.facts.places.where((x) => x.name == name).firstOrNull ??
          (stop == null || stop.lat == null
              ? null
              : NearbyPlace(
                  name: stop.name,
                  about: stop.about,
                  photo: stop.photo,
                  lat: stop.lat!,
                  lon: stop.lon!,
                  meters: 0,
                ));
      if (x == null) {
        return const TravelPage(
          title: 'This place left the plan',
          children: [],
        );
      }
      final story = ref.watch(_storyProvider((x.name, x.lat, x.lon))).value;
      final wet = stop?.day != null && (p.facts.on(stop!.day!)?.rain ?? 0) >= 1;
      final hint = _hint(x, wet: wet);
      final plans = ref.read(tripPlanServiceProvider);
      return PhotoPage(
        photo: story?.photo ?? x.photo,
        low: .6,
        children: [
          Semantics(
            header: true,
            child: Text(x.name, style: onPhotoTitle(context, 36)),
          ),
          const SizedBox(height: 8),
          if (story?.text ?? x.about case final t?)
            Text(
              t,
              maxLines: 7,
              overflow: TextOverflow.ellipsis,
              style: onPhotoBody(context),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 26,
            runSpacing: 10,
            children: [
              if (x.meters > 400)
                _Fact(
                  x.away.replaceFirst('About ', ''),
                  'from the middle of town',
                ),
              _Fact(spell(visitMinutes(x)), 'is usually enough'),
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(
                  AppIcons.info,
                  size: 22,
                  color: TravelPalette.onPhoto,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(hint, style: onPhotoBody(context))),
              ],
            ),
          ],
          const SizedBox(height: 18),
          TravelButton(
            stop == null
                ? 'Keep it in my days'
                : stop.day == null
                ? 'In your trip, no time yet'
                : 'In your plan, ${planDay.format(stop.day!)} ${stop.startMin == null ? '' : clock(stop.startMin!)}',
            key: const ValueKey('place_keep'),
            look: TravelButtonLook.photo,
            icon: stop == null ? AppIcons.add : AppIcons.check,
            onTap: () async {
              AscentHaptics.lightImpact();
              if (stop == null) {
                await plans.addMust(p.id, x);
              } else {
                context.open('/travel/plan/days?id=${p.id}');
              }
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _Plain(
                'Open in Maps',
                onTap: () =>
                    openMaps(context, ref, search: '${x.name}, ${p.row.place}'),
              ),
              if (stop != null)
                _Plain(
                  'Leave it out',
                  onTap: () async {
                    AscentHaptics.lightImpact();
                    await plans.bookings.removeStop(stop.id);
                    await plans.replan(p.id);
                    if (context.mounted) Navigator.of(context).maybePop();
                  },
                ),
            ],
          ),
          Text(
            placeCredit,
            textAlign: TextAlign.center,
            style: onPhotoSmall(context).copyWith(fontSize: 12.5),
          ),
        ],
      );
    },
  );

  /// Plain sense for the kind of place; nothing claimed about this one.
  static String? _hint(NearbyPlace x, {required bool wet}) {
    final t = '${x.name} ${x.about ?? ''}'.toLowerCase();
    if (RegExp('falls|waterfall').hasMatch(t)) {
      return 'Rocks near falling water are slippery. Wear shoes that grip.';
    }
    if (wet) return 'Rain is likely that day. Carry an umbrella.';
    if (RegExp(r'temple|mandir|gurdwara|mosque|dargah|monastery').hasMatch(t)) {
      return 'Shoes come off at the door. Keep shoulders and knees covered.';
    }
    if (RegExp(r'\bpass\b|peak|glacier').hasMatch(t)) {
      return 'Mountain roads close without notice. Ask locally that morning.';
    }
    if (RegExp(r'museum|palace|\bfort\b').hasMatch(t)) {
      return 'Many close one day a week. Check before you go.';
    }
    return null;
  }
}

typedef _Story = ({String? text, String? photo});
final _storyProvider = FutureProvider.autoDispose
    .family<_Story?, (String, double, double)>((ref, k) async {
      try {
        final (text, photo) = await ref
            .watch(tripScoutProvider)
            .story(k.$1, k.$2, k.$3);
        return (text: text, photo: photo);
      } catch (_) {
        return null;
      }
    });

class _Fact extends StatelessWidget {
  const _Fact(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: onPhotoTitle(context, 24)),
        Text(label, style: onPhotoSmall(context)),
      ],
    ),
  );
}

class _Plain extends StatelessWidget {
  const _Plain(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Flexible(
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s12,
            vertical: 12,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AscentTextStyles.label.copyWith(
              color: TravelPalette.onPhoto,
              fontSize: 15.5,
            ),
          ),
        ),
      ),
    ),
  );
}
