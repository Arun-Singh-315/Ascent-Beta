import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/nearby_finder.dart';
import '../../../core/travel/travel_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'bookings_screen.dart';
import 'travel_look.dart';

/// Around the hotel: a simple map by distance, places worth seeing to tick
/// into the trip, and one tap to food, medicine or an ATM on Maps.
class NearbyScreen extends ConsumerStatefulWidget {
  const NearbyScreen({super.key, required this.bookingId});
  final String bookingId;

  @override
  ConsumerState<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends ConsumerState<NearbyScreen> {
  List<NearbyPlace>? _places;
  final _picked = <String>{};
  String? _problem;
  bool _busy = false, _asked = false;

  Future<void> _find(BookingView b) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final r = await ref
          .read(nearbyFinderProvider)
          .find(
            b.row.address ?? b.row.title,
            known: b.row.lat == null
                ? null
                : LocationFix(b.row.lat!, b.row.lon!),
          );
      await ref.read(bookingServiceProvider).saveNearby(b.id, r.at, r.places);
      if (mounted) setState(() => _places = r.places);
    } on PlaceNotFound {
      _problem =
          'I can’t find “${b.row.address ?? b.row.title}” on the map. Add the '
          'town to its address, then try again.';
    } catch (_) {
      _problem = 'This needs internet the first time. After that it’s saved.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(BookingView b) async {
    final chosen = [
      for (final p in _places ?? const <NearbyPlace>[])
        if (_picked.contains(p.name)) p,
    ];
    final n = await ref
        .read(bookingServiceProvider)
        .addStops(b.row.tripId, chosen, day: b.row.startAt);
    if (!mounted) return;
    AscentSnackBar.success(
      context,
      message: n == 0
          ? 'Already in your trip'
          : '$n ${n == 1 ? 'place' : 'places'} added to your trip',
    );
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final b = ref.watch(bookingProvider(widget.bookingId)).value;
    if (b == null) return const TravelPage(children: []);
    final stops = ref.watch(tripStopsProvider(b.row.tripId)).value ?? const [];
    final inTrip = {for (final s in stops) s.name.toLowerCase()};
    final places = _places ??= BookingService.nearbyOf(b.row);
    if (places == null && !_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _find(b);
      });
    }
    final town = b.row.address ?? b.row.title;
    return TravelPage(
      title: 'Around ${b.row.title}',
      lead: 'Distances are straight-line.',
      footer: _picked.isEmpty
          ? null
          : TravelButton(
              'Add ${_picked.length} to the trip',
              key: const ValueKey('nearby_add'),
              onTap: () => _add(b),
            ),
      children: [
        if (places != null && places.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              height: 270,
              child: CustomPaint(
                painter: NearbyMap(
                  places: places.take(6).toList(),
                  at: LocationFix(b.row.lat ?? 0, b.row.lon ?? 0),
                  palette: context.travel,
                ),
                child: Semantics(
                  label:
                      'Map: ${[for (final p in places.take(6)) '${p.name}, ${p.away}'].join('. ')}',
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, find, icon) in const [
              ('Food', 'restaurants', AppIcons.restaurant),
              ('Medicine', 'medical store', AppIcons.medication),
              ('ATM', 'ATM', AppIcons.receiptLong),
              ('More on Maps', 'places to visit', AppIcons.mapFold),
            ])
              TravelChip(
                label,
                icon: icon,
                onTap: () => openMaps(context, ref, search: '$find near $town'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_busy) ...[
          const SizedBox(height: 30),
          Center(
            child: CircularProgressIndicator(color: context.travel.leafInk),
          ),
          const SizedBox(height: 12),
          Text(
            'Finding places worth your time…',
            textAlign: TextAlign.center,
            style: travelBody(context),
          ),
        ] else if (_problem != null)
          TravelNote(
            tone: TravelTone.clay,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _problem!,
                  style: travelBody(
                    context,
                  ).copyWith(color: context.travel.clay),
                ),
                const SizedBox(height: 10),
                TravelChip(
                  'Try again',
                  key: const ValueKey('nearby_retry'),
                  icon: AppIcons.sync,
                  onTap: () => _find(b),
                ),
              ],
            ),
          )
        else if (places != null && places.isEmpty)
          TravelNote(
            tone: TravelTone.sky,
            child: Text(
              'The open maps list nothing here yet. “More on Maps” shows '
              'what Google knows.',
              style: travelBody(context).copyWith(color: context.travel.skyInk),
            ),
          )
        else
          for (final p in places ?? const <NearbyPlace>[])
            TravelRow(
              key: ValueKey('near_${p.name}'),
              leading: _Thumb(p.photo),
              title: p.name,
              sub: [p.away, ?p.about].join('. '),
              end: TravelTick(
                _picked.contains(p.name) ||
                    inTrip.contains(p.name.toLowerCase()),
              ),
              onTap: inTrip.contains(p.name.toLowerCase())
                  ? null
                  : () => setState(
                      () => _picked.contains(p.name)
                          ? _picked.remove(p.name)
                          : _picked.add(p.name),
                    ),
            ),
        if (places != null && places.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Places from Wikipedia and Wikidata. Saved on this phone.',
                  style: travelSmall(context),
                ),
              ),
              const SizedBox(width: 10),
              TravelChip(
                'Look again',
                key: const ValueKey('nearby_again'),
                onTap: () => _find(b),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.url);
  final String? url;
  @override
  Widget build(BuildContext context) {
    const none = TravelIcon(AppIcons.place, tone: TravelTone.leaf, size: 52);
    if (url == null) return none;
    return ClipRRect(
      borderRadius: BorderRadius.circular(17),
      child: Image.network(
        url!,
        width: 52,
        height: 52,
        cacheWidth: 180,
        fit: BoxFit.cover,
        headers: const {'User-Agent': 'AscentTravel/1.0'},
        errorBuilder: (_, _, _) => none,
        excludeFromSemantics: true,
      ),
    );
  }
}

/// The hotel in the middle; each place in its true direction, on rings that
/// squeeze far ones closer so near and far both fit.
class NearbyMap extends CustomPainter {
  const NearbyMap({
    required this.places,
    required this.at,
    required this.palette,
  });
  final List<NearbyPlace> places;
  final LocationFix at;
  final TravelPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    canvas.drawRect(Offset.zero & size, Paint()..color = p.leafTint);
    final c = size.center(Offset.zero);
    final reach = size.shortestSide / 2 - 26;
    double r(int m) =>
        (math.log(1 + m / 120) / math.log(1 + 10000 / 120)).clamp(0.0, 1.0) *
        reach;
    const rings = [(500, '500 m'), (2000, '2 km'), (8000, '8 km')];
    for (final (m, _) in rings) {
      canvas.drawCircle(
        c,
        r(m),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = p.leafInk.withValues(alpha: .2)
          ..strokeWidth = 1.3,
      );
    }
    final taken = <Rect>[Rect.fromCircle(center: c, radius: 17)];
    // Places side by side share one dot, named after the first.
    final pins = <(NearbyPlace, Offset)>[];
    for (final x in places) {
      final dy = x.lat - at.lat;
      final dx = (x.lon - at.lon) * math.cos(at.lat * math.pi / 180);
      final len = math.max(math.sqrt(dx * dx + dy * dy), 1e-9);
      final pos = c + Offset(dx / len, -dy / len) * math.max(r(x.meters), 24.0);
      if (pins.any((o) => (o.$2 - pos).distance < 16)) continue;
      pins.add((x, pos));
      taken.add(Rect.fromCircle(center: pos, radius: 9));
    }
    for (final (x, pos) in pins) {
      canvas
        ..drawCircle(pos, 9, Paint()..color = p.card)
        ..drawCircle(pos, 6.5, Paint()..color = p.honey);
      final t = _layout(x.name, p.ink, 12.5, size.width * .42);
      // Whichever side has room and covers nothing.
      for (final o in [
        Offset(pos.dx + 13, pos.dy - t.height / 2),
        Offset(pos.dx - 13 - t.width, pos.dy - t.height / 2),
        Offset(pos.dx - t.width / 2, pos.dy + 11),
        Offset(pos.dx - t.width / 2, pos.dy - 11 - t.height),
      ]) {
        final box = o & t.size;
        if (box.left < 6 ||
            box.right > size.width - 6 ||
            box.top < 4 ||
            box.bottom > size.height - 4 ||
            taken.any((k) => k.overlaps(box))) {
          continue;
        }
        t.paint(canvas, o);
        taken.add(box);
        break;
      }
    }
    for (final (m, label) in rings) {
      final t = _layout(label, p.soft, 11, 200);
      for (final o in [
        c + Offset(-t.width / 2, r(m) - 1),
        c + Offset(-t.width / 2, -r(m) - t.height + 1),
      ]) {
        final box = o & t.size;
        if (taken.any((k) => k.overlaps(box))) continue;
        t.paint(canvas, o);
        taken.add(box);
        break;
      }
    }
    canvas
      ..drawCircle(c, 17, Paint()..color = p.card)
      ..drawCircle(c, 14, Paint()..color = p.leaf);
    final bed = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(AppIcons.hotel.codePoint),
        style: TextStyle(
          fontFamily: AppIcons.hotel.fontFamily,
          package: AppIcons.hotel.fontPackage,
          fontSize: 16,
          color: TravelPalette.onLeaf,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    bed.paint(canvas, c - bed.size.center(Offset.zero));
  }

  static TextPainter _layout(String s, Color color, double size, double max) =>
      TextPainter(
        text: TextSpan(
          text: s,
          style: AscentTextStyles.button.copyWith(color: color, fontSize: size),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: max);

  @override
  bool shouldRepaint(NearbyMap old) =>
      old.places != places || old.palette != palette || old.at != at;
}
