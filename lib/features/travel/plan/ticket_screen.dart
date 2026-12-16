import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_pics.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_share.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import 'plan_look.dart';
import 'plan_steps.dart';

/// The whole trip on one paper ticket, ready to share.
class TicketScreen extends StatelessWidget {
  const TicketScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: id,
    builder: (context, p) => PhotoPage(
      photo: p.row.photo,
      low: 1,
      children: [
        Semantics(
          header: true,
          child: Text(
            _booked(p) ? 'Booked. Your trip is real' : 'Your trip is real now',
            style: onPhotoTitle(context),
          ),
        ),
        const SizedBox(height: 16),
        _Print(child: TripTicket(plan: p)),
        const SizedBox(height: 16),
        PhotoGlass(
          key: const ValueKey('ticket_share'),
          onTap: () => context.open('/travel/plan/share?id=${p.id}'),
          child: Row(
            children: [
              const Icon(AppIcons.share, color: TravelPalette.onPhoto),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Share it with your friends',
                      style: travelStrong(
                        context,
                      ).copyWith(color: TravelPalette.onPhoto),
                    ),
                    Text(
                      'They see the plan, no app needed',
                      style: onPhotoSmall(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TravelButton(
          _booked(p) ? 'Get ready' : 'Book the way there',
          key: const ValueKey('ticket_next'),
          look: TravelButtonLook.photo,
          onTap: () => context.open(
            _booked(p)
                ? '/travel/plan/ready?id=${p.id}'
                : '/travel/plan/way?id=${p.id}',
          ),
        ),
      ],
    ),
  );
}

bool _booked(TripPlan p) => p.bookings.any((b) => b.kind.moves && !b.cancelled);

/// The ticket slides out once, like from a printer.
class _Print extends StatelessWidget {
  const _Print({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, c) => ClipRect(
            child: Align(
              alignment: Alignment.bottomCenter,
              heightFactor: v.clamp(.02, 1),
              child: c,
            ),
          ),
          child: child,
        );
}

class TripTicket extends StatelessWidget {
  const TripTicket({super.key, required this.plan});
  final TripPlan plan;

  @override
  Widget build(BuildContext context) {
    final p = plan, c = context.travel;
    final rides = p.bookings.where((b) => b.kind.moves && !b.cancelled);
    final out = rides.firstOrNull;
    final seen = p.stops.length;
    Widget cell(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: travelSmall(context)),
        Text(value, style: travelStrong(context)),
      ],
    );
    return Material(
      color: c.card,
      shape: const _TicketShape(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: TravelPalette.light.honey,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 11),
            child: Text(
              p.trip.trip.name,
              style: travelTitle(
                context,
                color: TravelPalette.onHoney,
              ).copyWith(fontSize: 22),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    _End(planDay.format(p.start), p.row.fromPlace ?? 'Home'),
                    Icon(
                      p.way == null ? AppIcons.arrowForward : wayIcon(p.way!),
                      color: c.leafInk,
                      size: 24,
                    ),
                    _End(planDay.format(p.days.last), 'Back home'),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 26,
                  runSpacing: 10,
                  children: [
                    if (out != null)
                      cell(out.kind.label, out.row.number ?? 'Booked')
                    else if (p.way != null)
                      cell('By', p.way!.label),
                    cell(
                      'Stay',
                      p.row.ownStay
                          ? 'Own place'
                          : countOf(
                              p.dayCount < 2 ? 1 : p.dayCount - 1,
                              'night',
                            ),
                    ),
                    cell('See', countOf(seen, 'place')),
                  ],
                ),
              ],
            ),
          ),
          CustomPaint(
            size: const Size.fromHeight(1.6),
            painter: _Perforation(c.line),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 13, 18, 15),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Wrap(
                  spacing: 4,
                  children: [
                    for (final (i, x) in p.trip.people.take(6).indexed)
                      TravelFace(x.name, i, size: 36),
                  ],
                ),
                _Stamp(
                  rides.isEmpty
                      ? 'TO BOOK'
                      : rides.any((b) => b.status == BookingStatus.waiting)
                      ? 'WAITING'
                      : 'BOOKED',
                  done: _booked(p),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _End extends StatelessWidget {
  const _End(this.big, this.small);
  final String big, small;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(big, style: travelHead(context, size: 20)),
      Text(small, style: travelSmall(context)),
    ],
  );
}

class _Stamp extends StatelessWidget {
  const _Stamp(this.text, {required this.done});
  final String text;
  final bool done;
  @override
  Widget build(BuildContext context) {
    final ink = done ? context.travel.leafInk : context.travel.clay;
    return Transform.rotate(
      angle: -.07,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(color: ink, width: 2.4),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: AscentTextStyles.label.copyWith(
            color: ink,
            fontSize: 14,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _Perforation extends CustomPainter {
  const _Perforation(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..strokeWidth = 1.8;
    for (var x = 18.0; x < size.width - 18; x += 11) {
      canvas.drawLine(Offset(x, 1), Offset(x + 6, 1), ink);
    }
  }

  @override
  bool shouldRepaint(_Perforation o) => o.color != color;
}

/// Rounded paper with a notch bitten from each side.
class _TicketShape extends ShapeBorder {
  const _TicketShape();
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final y = rect.bottom - 66;
    return Path.combine(
      PathOperation.difference,
      Path()
        ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(20))),
      Path()
        ..addOval(Rect.fromCircle(center: Offset(rect.left, y), radius: 9))
        ..addOval(Rect.fromCircle(center: Offset(rect.right, y), radius: 9)),
    );
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
  @override
  ShapeBorder scale(double t) => this;
}

// ── Sharing ───────────────────────────────────────────────────────────────

/// Share the trip piece by piece.
class TripShareScreen extends ConsumerStatefulWidget {
  const TripShareScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<TripShareScreen> createState() => _TripShareScreenState();
}

class _TripShareScreenState extends ConsumerState<TripShareScreen> {
  bool _busy = false;

  Future<void> _pdf(TripPlan p) async {
    if (_busy) return;
    setState(() => _busy = true);
    final photo = p.row.photo == null
        ? null
        : await ref.read(travelPicsProvider)?.get(p.row.photo!);
    final me = (await ref.read(databaseProvider).userProfileDao.getProfile())
        ?.name
        .trim();
    final files = ref.read(tripFilesProvider);
    final path = await files.pdf(
      '${p.trip.trip.name} plan',
      planPdf(p, photo: photo?.path, me: me?.split(' ').first),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (path == null) {
      AscentSnackBar.error(
        context,
        message: 'The PDF couldn’t be made. Send it as a message instead.',
      );
      return;
    }
    await files.send(path);
  }

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      Widget row(
        String key,
        IconData icon,
        String title,
        String sub,
        VoidCallback onTap, {
        bool busy = false,
      }) => InkWell(
        key: ValueKey(key),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 40,
                  child: busy
                      ? const Padding(
                          padding: EdgeInsets.all(9),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: TravelPalette.onPhoto,
                          ),
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            color: TravelPalette.glass,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            icon,
                            size: 21,
                            color: TravelPalette.onPhoto,
                          ),
                        ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: travelStrong(
                          context,
                        ).copyWith(color: TravelPalette.onPhoto),
                      ),
                      Text(sub, style: onPhotoSmall(context)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return PhotoPage(
        photo: p.row.photo,
        low: .7,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Share the trip, piece by piece',
              style: onPhotoTitle(context, 32),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'You choose what each person sees.',
            style: onPhotoBody(context),
          ),
          const SizedBox(height: AppSpace.s16),
          PhotoGlass(
            onTap: null,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                row(
                  'share_message',
                  AppIcons.whatsapp,
                  'The plan as a message',
                  'Days and places, ready for a group chat',
                  () => showShareMenu(
                    context,
                    planShareText(p),
                    title: 'Share the plan',
                  ),
                ),
                row(
                  'share_pdf',
                  AppIcons.filePdf,
                  'The plan as a PDF',
                  'Days, bookings and weather, to keep or print',
                  () => _pdf(p),
                  busy: _busy,
                ),
                row(
                  'share_bookings',
                  AppIcons.ticket,
                  'Tickets and rooms',
                  p.bookings.isEmpty
                      ? 'Nothing booked yet'
                      : 'Open one to send its seats and PNR',
                  () => context.open('/travel/bookings?trip=${p.id}'),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
