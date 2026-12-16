import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/travel_pics.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/travel_look.dart';

/// A place's photo: from the phone once seen. Until it arrives, or when
/// there is none, a calm coloured tile (or drawn hills on full pages).
class PlacePhoto extends ConsumerWidget {
  const PlacePhoto(this.url, {super.key, this.name, this.full = false});
  final String? url;

  /// Said by a screen reader; null when words beside it say it already.
  final String? name;
  final bool full;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = url == null ? null : ref.watch(placePicProvider(url!)).value;
    final calm = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: Duration(milliseconds: calm ? 0 : 320),
      layoutBuilder: (now, before) =>
          Stack(fit: StackFit.expand, children: [...before, ?now]),
      child: file != null
          ? Image.file(
              file,
              key: ValueKey(url),
              fit: BoxFit.cover,
              cacheWidth: full ? 1280 : 500,
              semanticLabel: name,
              excludeFromSemantics: name == null,
              errorBuilder: (_, _, _) => _Blank(full: full),
            )
          : _Blank(full: full, key: const ValueKey('blank')),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank({super.key, required this.full});
  final bool full;
  @override
  Widget build(BuildContext context) => full
      ? const CustomPaint(painter: _Hills(), child: SizedBox.expand())
      : ColoredBox(
          color: context.travel.leafTint,
          child: Center(
            child: Icon(
              AppIcons.place,
              size: 24,
              color: context.travel.leafInk.withValues(alpha: .55),
            ),
          ),
        );
}

/// Evening hills with a road, drawn: what a trip wears until it has its own
/// photo. Never a photo of somewhere else.
class _Hills extends CustomPainter {
  const _Hills();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: TravelPalette.dusk,
        ).createShader(Offset.zero & size),
    );
    canvas.drawCircle(
      Offset(w * .72, h * .3),
      w * .085,
      Paint()..color = TravelPalette.light.honey,
    );
    Path ridge(double y, double lift, double lean) => Path()
      ..moveTo(0, h * y)
      ..cubicTo(
        w * (.2 + lean),
        h * (y - lift),
        w * (.34 + lean),
        h * (y - lift * .4),
        w * (.52 + lean),
        h * (y - lift * .1),
      )
      ..cubicTo(
        w * (.7 + lean),
        h * (y + lift * .2),
        w * .86,
        h * (y - lift),
        w,
        h * (y - lift * .6),
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    for (final (i, c) in TravelPalette.hills.indexed) {
      canvas.drawPath(
        ridge(.44 + i * .13, .12 - i * .02, i.isOdd ? .1 : -.04),
        Paint()..color = c,
      );
    }
  }

  @override
  bool shouldRepaint(_Hills old) => false;
}

/// The photo behind "Where to next?", and only there.
class InvitePhoto extends StatelessWidget {
  const InvitePhoto({super.key});
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/travel/arch.jpg',
    fit: BoxFit.cover,
    alignment: Alignment.topCenter,
    excludeFromSemantics: true,
  );
}

/// A small rounded photo for rows.
class PhotoThumb extends StatelessWidget {
  const PhotoThumb(this.url, {super.key, this.size = 56});
  final String? url;
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .3),
    child: SizedBox.square(dimension: size, child: PlacePhoto(url)),
  );
}

/// The shade that keeps white words readable over any photo.
class PhotoShade extends StatelessWidget {
  const PhotoShade({super.key, this.low = .62});

  /// Where the dark part begins, from the top.
  final double low;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          TravelPalette.photoShadeTop,
          TravelPalette.photoShadeNone,
          TravelPalette.photoShade,
        ],
        stops: [0, .22, low],
      ),
    ),
  );
}

/// A full photo with its words at the bottom and a way back.
class PhotoPage extends StatelessWidget {
  const PhotoPage({
    super.key,
    required this.photo,
    required this.children,
    this.actions = const [],
    this.onBack,
    this.low = .62,
    this.resize = true,
  });
  final String? photo;
  final List<Widget> children, actions;
  final VoidCallback? onBack;
  final double low;
  final bool resize;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: TravelPalette.dark.page,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PlacePhoto(photo, full: true),
          PhotoShade(low: low),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                // Words sit at the bottom; a tall page starts there too.
                reverse: true,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            TravelRoundButton(
                              icon: AppIcons.arrowBack,
                              label: 'Back',
                              onPhoto: true,
                              onTap:
                                  onBack ??
                                  () => Navigator.of(context).maybePop(),
                            ),
                            const Spacer(),
                            ...actions,
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.s20,
                          AppSpace.s24,
                          AppSpace.s20,
                          AppSpace.s16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: children,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

TextStyle onPhotoTitle(BuildContext context, [double size = 34]) =>
    travelTitle(context, color: TravelPalette.onPhoto).copyWith(fontSize: size);
TextStyle onPhotoBody(BuildContext context) => AscentTextStyles.row.copyWith(
  color: TravelPalette.onPhoto,
  fontSize: 16,
  height: 1.42,
);
TextStyle onPhotoSmall(BuildContext context) =>
    AscentTextStyles.meta.copyWith(color: TravelPalette.onPhoto, fontSize: 14);

/// The yellow station name board.
class StationBoard extends StatelessWidget {
  const StationBoard(this.name, {super.key, this.sub});
  final String name;
  final String? sub;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: TravelPalette.light.honey,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: TravelPalette.onHoney, width: 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name.toUpperCase(),
            textAlign: TextAlign.center,
            style: AscentTextStyles.nowTitle.copyWith(
              color: TravelPalette.onHoney,
              fontSize: 21,
              letterSpacing: 1.1,
              height: 1.15,
            ),
          ),
          if (sub != null)
            Text(
              sub!,
              textAlign: TextAlign.center,
              style: AscentTextStyles.meta.copyWith(
                color: TravelPalette.onHoney,
                fontSize: 13,
              ),
            ),
        ],
      ),
    ),
  );
}

/// "Sat 19 Dec".
final planDay = DateFormat('EEE d MMM');

/// "9:00 am" from minutes after midnight.
String clock(int minutes) => DateFormat(
  'h:mm a',
).format(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60)).toLowerCase();

/// "35 min", "4 h", "8 h 10 min".
String spell(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m min';
  if (h >= 10 || m == 0) return '${(minutes / 60).round()} h';
  return '$h h ${(m / 5).round() * 5} min';
}

String countOf(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';

/// "24° by day, 9° at night" over the trip's days; null without weather.
String? tempsOf(TripFacts f) {
  if (f.weather.isEmpty) return null;
  final hi = f.weather.fold(0, (a, w) => a + w.high) / f.weather.length;
  final lo = f.weather.fold(0, (a, w) => a + w.low) / f.weather.length;
  return '${hi.round()}° / ${lo.round()}°';
}

IconData wayIcon(TripWay w) => switch (w) {
  TripWay.train => AppIcons.train,
  TripWay.fly => AppIcons.flight,
  TripWay.bus => AppIcons.bus,
  TripWay.drive => AppIcons.taxi,
};

/// Where names and photos come from; shown wherever they are used.
const placeCredit = 'Facts and photos from Wikipedia and Wikivoyage';
