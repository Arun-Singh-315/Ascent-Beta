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
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../home/v7/home_region.dart';
import 'bill_sheet.dart';
import 'booking/bookings_screen.dart';
import 'booking/ticket_found.dart';
import 'journey/trip_at_hand.dart';
import 'travel_ui.dart';
import 'live/now_panel.dart';
import 'visit_sheet.dart';

/// Home's Travel section. On a trip it is the trip's own live view, the
/// same as the top of the trip page: setting out, the train and how late it
/// is, landing (a cab, the hotel), or the next place with its way there and
/// "Been there", and in the evening the day written for you. Under it, what
/// the trip has cost with a quiet "Add a spend". With a trip ahead: that
/// trip's card. With none: where to next. Visits waiting for a bill or
/// photos ask once underneath (Arun, 20 Dec 2026: no old "I'm here / Add
/// bill" buttons on Home; saving a place stays on Travel and the trip).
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
    final ahead = live == null && ref.watch(tripAtHandProvider) != null;
    final prompts = ref.watch(visitPromptsProvider).value ?? const [];
    final now = DateTime.now();
    return HomeRegion(
      key: const ValueKey('home_travel_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.travel,
            title: live == null
                ? 'Travel'
                : [live.trip.name, ?live.dayLabel(now)].join(' · '),
            tint: tint,
            trailing: AscentSmallButton.ghost(
              key: const ValueKey('home_travel_open'),
              label: live == null ? 'All' : 'Trip',
              semanticLabel: live == null ? 'Open Travel' : 'Open the trip',
              onPressed: () => context.open(
                live == null ? '/travel' : '/travel/trip?id=${live.id}',
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (live != null) ...[
            NowPanel(
              key: const ValueKey('home_trip_now'),
              trip: live,
              offerFollow: false,
            ),
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 1, color: t.separator),
            _Spend(
              total: live.total,
              people: live.people.length,
              onAdd: () => showBillSheet(context, tripId: live.id),
            ),
          ] else if (ahead)
            const TripAtHand()
          else
            const _QuickTripStarter(),
          const TicketFoundCard(),
          // On a trip the live view already shows the ticket.
          if (live == null) const NextBookingCard(withinDays: 7),
          for (final p in prompts.take(2)) ...[
            const SizedBox(height: 12),
            _Prompt(key: ValueKey('prompt_${p.visit.id}'), prompt: p),
          ],
        ],
      ),
    );
  }
}

/// "₹1,450 spent on this trip · ₹725 each", with a quiet "Add a spend".
class _Spend extends StatelessWidget {
  const _Spend({
    required this.total,
    required this.people,
    required this.onAdd,
  });
  final double total;
  final int people;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final line = total <= 0
        ? 'Nothing spent yet'
        : [
            '${rupees(total)} spent',
            if (people > 1) '${rupees(total / people)} each',
          ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              line,
              key: const ValueKey('home_trip_spent'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                fontSize: 14,
              ),
            ),
          ),
          AscentSmallButton.ghost(
            key: const ValueKey('home_travel_bill'),
            label: 'Add a spend',
            glyph: AscentGlyph.money,
            onPressed: onAdd,
          ),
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

/// Home's 1-tap Travel starter: crisp caption + inline destination input
/// ("Delhi") that opens the guided planner directly.
class _QuickTripStarter extends StatefulWidget {
  const _QuickTripStarter();

  @override
  State<_QuickTripStarter> createState() => _QuickTripStarterState();
}

class _QuickTripStarterState extends State<_QuickTripStarter> {
  final _dest = TextEditingController();

  @override
  void dispose() {
    _dest.dispose();
    super.dispose();
  }

  void _go() {
    final q = _dest.text.trim();
    AscentHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    context.open(
      q.isEmpty
          ? '/travel/v2/basics'
          : '/travel/v2/basics?name=${Uri.encodeComponent(q)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      key: const ValueKey('home_travel_empty'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Where are you heading next?',
          style: AscentTextStyles.label.copyWith(color: t.label),
        ),
        const SizedBox(height: 3),
        Text(
          'Type a city and Ascent guides your tickets, days & smart checklist.',
          style: AscentTextStyles.meta.copyWith(
            color: t.labelSecondary,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          decoration: BoxDecoration(
            color: t.recessed.withValues(alpha: .45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.separator),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('home_travel_input'),
                  controller: _dest,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _go(),
                  style: AscentTextStyles.row.copyWith(color: t.label),
                  decoration: InputDecoration(
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: 'e.g. Delhi, Goa, Jaipur',
                    hintStyle: AscentTextStyles.row.copyWith(
                      color: t.labelTertiary,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AscentButton.primary(
                key: const ValueKey('home_travel_plan'),
                label: 'Plan ›',
                compact: true,
                onPressed: _go,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
