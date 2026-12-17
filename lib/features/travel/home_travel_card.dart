import '../../core/services/haptics.dart';
import '../../shared/widgets/row_chevron.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/features/feature_registry.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/utils/human_time.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../home/v7/home_region.dart';
import 'bill_sheet.dart';
import 'booking/bookings_screen.dart';
import 'booking/ticket_found.dart';
import 'journey/trip_at_hand.dart';
import 'travel_ui.dart';
import 'visit_sheet.dart';

/// Home's Travel section, in the Home v7 style. On a trip: its name, day,
/// spend and places, with I'm here, Add bill and Open trip. With a trip
/// ahead: when it is and what it needs next. Otherwise a quick capture: "Save where you are" with I'm here in one tap. Recent
/// visits waiting for a bill or photos ask once underneath.
class HomeTravelCard extends ConsumerWidget {
  const HomeTravelCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.travel)) {
      return const SizedBox.shrink();
    }
    final t = context.tokens;
    final tint = travelTint(context);
    final live = ref.watch(liveTripProvider);
    final prompts = ref.watch(visitPromptsProvider).value ?? const [];
    final now = DateTime.now();
    return HomeRegion(
      key: const ValueKey('home_travel_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.travel,
            title: 'Travel',
            tint: tint,
            trailing: AscentSmallButton.ghost(
              label: 'All',
              semanticLabel: 'Open Travel',
              onPressed: () => context.open('/travel'),
            ),
          ),
          const SizedBox(height: 10),
          if (live != null) ...[
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => context.open('/travel/trip?id=${live.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ON A TRIP · ${(live.dayLabel(now) ?? '').toUpperCase()}',
                    style: AscentTextStyles.eyebrow.copyWith(color: tint),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    live.trip.name,
                    style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (live.total > 0) '${rupees(live.total)} spent',
                      '${live.visits.length} ${live.visits.length == 1 ? 'place' : 'places'}',
                      if (live.people.length > 1)
                        '${live.people.length} people',
                    ].join(' · '),
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                AscentSmallButton.filled(
                  key: const ValueKey('home_here'),
                  label: 'I’m here',
                  glyph: AscentGlyph.travel,
                  onPressed: () => showHereSheet(context),
                ),
                AscentSmallButton(
                  key: const ValueKey('home_travel_bill'),
                  label: 'Add bill',
                  glyph: AscentGlyph.money,
                  onPressed: () => showBillSheet(context, tripId: live.id),
                ),
              ],
            ),
          ] else if (ref.watch(tripAtHandProvider) != null) ...[
            const TripAtHand(),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: AscentSmallButton(
                key: const ValueKey('home_here'),
                label: 'I’m here',
                glyph: AscentGlyph.travel,
                onPressed: () => showHereSheet(context),
              ),
            ),
          ] else
            // Quick capture: one tap saves where you are.
            Material(
              color: tint.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                key: const ValueKey('home_here'),
                borderRadius: BorderRadius.circular(20),
                onTap: () => showHereSheet(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: tint.withValues(alpha: .15),
                          shape: BoxShape.circle,
                        ),
                        child: AscentIcon(
                          AscentGlyph.travel,
                          size: 22,
                          color: tint,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Save where you are',
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                            Text(
                              'One tap',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IgnorePointer(
                        child: AscentSmallButton.filled(
                          label: 'I’m here',
                          onPressed: () {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const TicketFoundCard(),
          const NextBookingCard(withinDays: 7),
          for (final p in prompts.take(2)) ...[
            const SizedBox(height: 12),
            _Prompt(key: ValueKey('prompt_${p.visit.id}'), prompt: p),
          ],
        ],
      ),
    );
  }
}

/// "Thalassa · last night — Add the bill?" with one-tap answers.
class _Prompt extends ConsumerWidget {
  const _Prompt({super.key, required this.prompt});
  final VisitPrompt prompt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final v = prompt.visit;
    final ask = !prompt.hasBill
        ? (v.kind == 'food' ? 'Add the bill?' : 'Any bill to add?')
        : 'Add photos from here?';
    return Container(
      padding: const EdgeInsets.all(AppSpace.s12),
      decoration: BoxDecoration(
        color: g.recessed,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => showVisitSheet(context, v.id),
            child: Row(
              children: [
                VisitTile(kind: v.kind),
                const SizedBox(width: AppSpace.s8),
                Expanded(
                  child: Text(
                    '${v.name} · ${humanWhen(v.at)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
                  ),
                ),
                const RowChevron(),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            ask,
            style: AscentTextStyles.caption.copyWith(color: g.inkSecondary),
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (!prompt.hasBill)
                AscentSmallButton.filled(
                  key: const ValueKey('prompt_bill'),
                  label: 'Add bill',
                  onPressed: () => showBillSheet(
                    context,
                    tripId: v.tripId,
                    visitId: v.id,
                    title: v.name,
                  ),
                ),
              if (prompt.photos == 0)
                AscentSmallButton(
                  key: const ValueKey('prompt_photos'),
                  label: 'Photos',
                  onPressed: () => addVisitPhotos(context, ref, v.id),
                ),
              AscentSmallButton.ghost(
                key: const ValueKey('prompt_skip'),
                label: 'Skip',
                onPressed: () {
                  AscentHaptics.selectionClick();
                  ref.read(travelServiceProvider).settleVisit(v.id);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
