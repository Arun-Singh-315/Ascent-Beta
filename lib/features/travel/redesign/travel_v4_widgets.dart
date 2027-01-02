import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/motion/ascent_motion.dart';
import '../money/settle_screens.dart' show QrView;

/// Pure readiness summary combining bookings, docs, checklist items, and
/// packed Care medication doses (when tracked).
class TripReadinessData {
  const TripReadinessData({
    required this.done,
    required this.total,
    required this.gapLabel,
  });

  final int done;
  final int total;
  final String? gapLabel;

  double get ratio => total <= 0 ? 1.0 : (done / total).clamp(0.0, 1.0);
  int get percent => (ratio * 100).round();
  bool get allReady => total <= 0 || done >= total;
}

TripReadinessData computeTripReadiness({
  required TripPendingSummary summary,
  required (int done, int total) doses,
  required bool hasCareDoses,
}) {
  final doseTotal = hasCareDoses ? doses.$2 : 0;
  final doseDone = hasCareDoses ? doses.$1 : 0;
  final total = summary.bookingsTotal + summary.docsTotal + doseTotal;
  final done = summary.bookingsDone + summary.docsReady + doseDone;
  final missingBookings = summary.bookingsTotal - summary.bookingsDone;
  final missingDocs = summary.docsTotal - summary.docsReady;
  final missingDoses = doseTotal - doseDone;
  final gap = summary.items.isNotEmpty
      ? summary.items.first.title
      : missingDoses > 0
      ? 'Pack $missingDoses med dose${missingDoses == 1 ? '' : 's'}'
      : missingDocs > 0
      ? '$missingDocs doc${missingDocs == 1 ? '' : 's'} pending'
      : missingBookings > 0
      ? '$missingBookings booking${missingBookings == 1 ? '' : 's'} left'
      : null;
  return TripReadinessData(done: done, total: total, gapLabel: gap);
}

/// Live Flighty-style transit telemetry derived honestly from bookings and
/// trip dates — zero fake server calls, zero idle polling overhead.
class LiveJourneyStatus {
  const LiveJourneyStatus({
    required this.label,
    required this.detail,
    required this.progress,
    required this.isLive,
    required this.icon,
  });

  final String label;
  final String detail;
  final double progress;
  final bool isLive;
  final IconData icon;
}

String _formatCompactDuration(Duration d) {
  final totalMin = d.inMinutes.abs();
  final days = totalMin ~/ (60 * 24);
  final hours = (totalMin % (60 * 24)) ~/ 60;
  final mins = totalMin % 60;
  if (days >= 2) return '${days}d';
  if (days == 1) return hours > 0 ? '1d ${hours}h' : '1d';
  if (hours > 0) return mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
  return '${math.max(1, mins)}m';
}

LiveJourneyStatus? computeLiveJourneyStatus({
  required TripView trip,
  required TripItinerary it,
  required List<BookingView> bookings,
  required DateTime now,
}) {
  if (trip.ended) {
    return const LiveJourneyStatus(
      label: 'Completed',
      detail: 'Trip wrapped · view recap',
      progress: 1.0,
      isLive: false,
      icon: AppIcons.checkCircle,
    );
  }

  final moving =
      bookings
          .where((b) => !b.cancelled && b.kind.moves && !isDocBooking(b))
          .toList()
        ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));

  final fmtTime = DateFormat('h:mm a');

  // 1. Check if actively en route on a timed leg right now.
  for (final b in moving) {
    final start = b.row.startAt;
    final end = b.row.endAt;
    if (end != null &&
        !now.isBefore(start) &&
        now.isBefore(end) &&
        end.isAfter(start)) {
      final totalMin = end.difference(start).inMinutes.clamp(1, 100000);
      final elapsed = now.difference(start).inMinutes.clamp(0, totalMin);
      final pct = elapsed / totalMin;
      final left = end.difference(now);
      return LiveJourneyStatus(
        label: 'En route · ${(pct * 100).round()}%',
        detail:
            '${_formatCompactDuration(left)} left · Arr ${fmtTime.format(end)}',
        progress: pct.clamp(0.06, 0.96),
        isLive: true,
        icon: b.kind == BookingKind.flight
            ? AppIcons.flightTakeoff
            : b.kind == BookingKind.train
            ? AppIcons.train
            : AppIcons.taxi,
      );
    }
  }

  // 2. Next upcoming departure within 48 hours.
  final nextLeg = moving.where((b) => b.row.startAt.isAfter(now)).firstOrNull;
  if (nextLeg != null) {
    final until = nextLeg.row.startAt.difference(now);
    if (until.inHours <= 48) {
      final lead = (1.0 - (until.inMinutes / (48 * 60))).clamp(0.08, 0.92);
      final modeIcon = nextLeg.kind == BookingKind.flight
          ? AppIcons.flightTakeoff
          : nextLeg.kind == BookingKind.train
          ? AppIcons.train
          : AppIcons.taxi;
      // Smart "Leave by" buffer inside T-6h so travellers never miss boarding.
      String detail =
          '${nextLeg.headline} · ${fmtTime.format(nextLeg.row.startAt)}';
      if (until.inHours <= 6) {
        final bufferMins = switch (nextLeg.kind) {
          BookingKind.flight => it.isInternational ? 90 : 60,
          BookingKind.train => 30,
          _ => 20,
        };
        final leaveBy = nextLeg.row.startAt.subtract(
          Duration(minutes: bufferMins),
        );
        if (leaveBy.isAfter(now)) {
          detail = 'Leave by ${fmtTime.format(leaveBy)} · ${nextLeg.headline}';
        }
      }
      return LiveJourneyStatus(
        label: 'Departs in ${_formatCompactDuration(until)}',
        detail: detail,
        progress: lead,
        isLive: until.inHours <= 6,
        icon: modeIcon,
      );
    }
  }

  // 3. Explicitly live in-city trip day counter.
  final live = isTripExplicitlyLive(trip, it);
  if (live) {
    final start = trip.trip.startDay ?? it.startedAt;
    final end = trip.trip.endDay;
    if (start != null && end != null && !end.isBefore(start)) {
      final totalDays = math.max(1, calendarDays(start, end) + 1);
      final curDay = (calendarDays(start, now) + 1).clamp(1, totalDays);
      return LiveJourneyStatus(
        label: 'Day $curDay of $totalDays · Live',
        detail: nextLeg != null
            ? 'Next: ${nextLeg.headline}'
            : 'In progress · offline ready',
        progress: (curDay / totalDays).clamp(0.12, 0.98),
        isLive: true,
        icon: AppIcons.myLocation,
      );
    }
    return const LiveJourneyStatus(
      label: 'Live journey',
      detail: 'In progress · offline ready',
      progress: 0.45,
      isLive: true,
      icon: AppIcons.myLocation,
    );
  }

  // 4. Upcoming trip countdown beyond 48 hours.
  final dep = earliestDepartureDate(trip, bookings);
  if (dep != null) {
    final today = DateTime(now.year, now.month, now.day);
    final daysLeft = calendarDays(today, dep);
    if (daysLeft > 0) {
      return LiveJourneyStatus(
        label: daysLeft == 1 ? 'Starts tomorrow' : 'In $daysLeft days',
        detail: nextLeg != null
            ? nextLeg.headline
            : DateFormat('EEE, d MMM').format(dep),
        progress: (1.0 - (daysLeft / 30.0)).clamp(0.08, 0.85),
        isLive: false,
        icon: AppIcons.schedule,
      );
    }
  }

  return null;
}

/// Crisp Apple Fitness-style readiness ring placed inside the Harbor Navy
/// hero card (zero raw hex colors; finite ease-out sweep).
class TripReadinessRing extends StatelessWidget {
  const TripReadinessRing({
    super.key,
    required this.ratio,
    this.size = 50,
    this.strokeWidth = 4.5,
    this.onDark = true,
  });

  final double ratio;
  final double size;
  final double strokeWidth;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final t = context.tokens;
    final target = ratio.clamp(0.0, 1.0);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final track = onDark ? tr.heroInk.withValues(alpha: 0.22) : tr.line;
    final active = target >= 0.999
        ? CalmBluePalette.glassStatusReady
        : (onDark ? tr.heroInk : t.action);
    final ink = onDark ? tr.heroInk : t.label;

    return Semantics(
      label: 'Trip readiness ${(target * 100).round()} percent',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduce ? target : 0, end: target),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        builder: (_, value, _) => SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size.square(size),
                painter: _ReadinessRingPainter(
                  value: value,
                  strokeWidth: strokeWidth,
                  trackColor: track,
                  activeColor: active,
                ),
              ),
              Text(
                '${(value * 100).round()}%',
                style: AscentTextStyles.tabular(AscentTextStyles.meta).copyWith(
                  color: ink,
                  fontSize: size * 0.24,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadinessRingPainter extends CustomPainter {
  const _ReadinessRingPainter({
    required this.value,
    required this.strokeWidth,
    required this.trackColor,
    required this.activeColor,
  });

  final double value;
  final double strokeWidth;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    if (value > 0.005) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * value.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ReadinessRingPainter old) =>
      old.value != value ||
      old.strokeWidth != strokeWidth ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}

/// Flighty-inspired compact live journey telemetry bar rendered inside a
/// Harbor Navy boarding-pass hero.
class LiveJourneyStrip extends StatelessWidget {
  const LiveJourneyStrip({super.key, required this.status});

  final LiveJourneyStatus status;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final target = status.progress.clamp(0.04, 1.0);
    final accent = status.isLive
        ? CalmBluePalette.glassStatusReady
        : tr.heroInk;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s10,
        vertical: AppSpace.s8,
      ),
      decoration: BoxDecoration(
        color: tr.heroPill,
        borderRadius: AppGeometry.roundedr12,
        border: Border.all(color: tr.heroInk.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (status.isLive) ...[
                AscentLivePulse(color: accent, size: 7, active: true),
                const SizedBox(width: 6),
              ] else ...[
                Icon(status.icon, size: 13.5, color: tr.heroInk),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  status.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: tr.heroInk,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: reduce ? target : 0.04, end: target),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 520),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 3.5,
                backgroundColor: tr.heroInk.withValues(alpha: 0.18),
                color: accent,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            status.detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: tr.heroMuted,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// True Apple Wallet 3D perspective Y-axis flip container between a boarding
/// pass front face and a black-on-white scannable QR pass back face.
class WalletFlipPass extends StatefulWidget {
  const WalletFlipPass({
    super.key,
    required this.flipped,
    required this.front,
    required this.back,
    this.duration = const Duration(milliseconds: 500),
  });

  final bool flipped;
  final Widget front;
  final Widget back;
  final Duration duration;

  @override
  State<WalletFlipPass> createState() => _WalletFlipPassState();
}

class _WalletFlipPassState extends State<WalletFlipPass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.flipped ? 1.0 : 0.0,
    );
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutCubic);
  }

  @override
  void didUpdateWidget(covariant WalletFlipPass oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flipped != widget.flipped) {
      final reduce = MediaQuery.disableAnimationsOf(context);
      if (reduce) {
        _ctrl.value = widget.flipped ? 1.0 : 0.0;
      } else if (widget.flipped) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, _) {
        final angle = _anim.value * math.pi;
        final showBack = _anim.value >= 0.5;
        final sheenOpacity = math.sin(_anim.value * math.pi) * 0.16;

        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle),
          child: Stack(
            children: [
              showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()..rotateY(math.pi),
                      child: widget.back,
                    )
                  : widget.front,
              if (sheenOpacity > 0.005)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            TravelPalette.onPhoto.withValues(alpha: 0),
                            TravelPalette.onPhoto.withValues(
                              alpha: sheenOpacity,
                            ),
                            TravelPalette.onPhoto.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Scannable black-on-white QR pass back face for [WalletFlipPass].
/// Always renders black ink on pure white paper, even in dark mode.
class WalletPassQrBack extends StatelessWidget {
  const WalletPassQrBack({
    super.key,
    required this.title,
    required this.subtitle,
    required this.qrPayload,
    required this.refLabel,
    required this.refValue,
    required this.onCopyRef,
    required this.onShareSafe,
    required this.onFlipBack,
    this.metaChips = const [],
    this.onOpenPdf,
    this.pdfButtonLabel = 'Open original PDF',
  });

  final String title;
  final String subtitle;
  final String qrPayload;
  final String refLabel;
  final String? refValue;
  final VoidCallback? onCopyRef;
  final VoidCallback onShareSafe;
  final VoidCallback onFlipBack;
  final List<(String label, String value)> metaChips;
  final VoidCallback? onOpenPdf;
  final String pdfButtonLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.line),
        boxShadow: Theme.of(context).brightness == Brightness.dark
            ? null
            : [
                BoxShadow(
                  color: p.ink.withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.heroTop, p.heroBottom],
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PASS SUMMARY QR',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: p.heroMuted,
                          fontSize: 10.5,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: p.heroInk,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: p.heroMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: p.heroPill,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    key: const ValueKey('wallet_flip_back_btn'),
                    onTap: () {
                      AscentHaptics.selectionClick();
                      onFlipBack();
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(AppIcons.swapHoriz, size: 15, color: p.heroInk),
                          const SizedBox(width: 5),
                          Text(
                            'Details',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.heroInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Strictly black-on-white scannable QR surface in both light & dark mode.
          Container(
            color: TravelPalette.codePaper,
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: TravelPalette.codePaper,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: TravelPalette.codeInk.withValues(alpha: 0.1),
                    ),
                  ),
                  child: QrView(qrPayload, size: 172),
                ),
                const SizedBox(height: 10),
                Text(
                  'Summary code for quick lookup · scan original PDF at gates',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.meta.copyWith(
                    color: TravelPalette.codeInk.withValues(alpha: 0.62),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (metaChips.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (k, v) in metaChips)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: p.wash,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$k · ',
                                style: AscentTextStyles.meta.copyWith(
                                  color: p.soft,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                v,
                                style:
                                    AscentTextStyles.tabular(
                                      AscentTextStyles.meta,
                                    ).copyWith(
                                      color: p.ink,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (onOpenPdf != null) ...[
                  FilledButton.icon(
                    key: const ValueKey('wallet_open_pdf_btn'),
                    onPressed: () {
                      AscentHaptics.lightImpact();
                      onOpenPdf!();
                    },
                    icon: const Icon(AppIcons.filePdf, size: 17),
                    label: Text(pdfButtonLabel),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.leaf,
                      foregroundColor: TravelPalette.onLeaf,
                      minimumSize: const Size(44, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    if (refValue != null && onCopyRef != null) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onCopyRef,
                          icon: Icon(AppIcons.copy, size: 15, color: p.ink),
                          label: Text(
                            'Copy $refLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.label.copyWith(
                              color: p.ink,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.ink,
                            side: BorderSide(color: p.line),
                            backgroundColor: p.wash,
                            minimumSize: const Size(44, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onShareSafe,
                        icon: Icon(AppIcons.iosShare, size: 15, color: p.ink),
                        label: Text(
                          'Share safe',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.label.copyWith(
                            color: p.ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.ink,
                          side: BorderSide(color: p.line),
                          backgroundColor: p.wash,
                          minimumSize: const Size(44, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
