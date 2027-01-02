import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_links.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/utils/uuid.dart';
import '../../../core/validation/input_validators.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'itinerary_sheets.dart';
import 'travel_chrome.dart';

enum _ItineraryTab { plan, visited }

const _kLocalModes = [
  'Metro',
  'Ride-share',
  'Auto',
  'Rental car',
  'Self drive',
];

/// Pure Apple-white Local Arrival & Dual Itinerary (`/travel/plan?id=`):
/// - Multi-city Chapter Switcher with read-only locked snapshot guard & Unlock.
/// - Chronological Day-by-Day timeline headers (`Day 1 · 18 Dec`, `Unscheduled`).
/// - Interactive transit quick-picks + arrival ride check-in switch.
/// - Clean `Plan` / `Visited` switcher (live GPS check-in strictly while Live).
/// - Helpful offline WhatsApp import preview card when empty (zero dead space!).
class TripLocalPlanScreen extends ConsumerStatefulWidget {
  const TripLocalPlanScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<TripLocalPlanScreen> createState() =>
      _TripLocalPlanScreenState();
}

const _kAllCitiesKey = '__all__';

class _TripLocalPlanScreenState extends ConsumerState<TripLocalPlanScreen> {
  final _eventCtrl = TextEditingController();
  final _localCtrl = TextEditingController();
  bool _seededLocal = false;
  _ItineraryTab _tab = _ItineraryTab.plan;
  String? _viewingCityId;
  int? _selectedDayIndex;

  @override
  void dispose() {
    _eventCtrl.dispose();
    _localCtrl.dispose();
    super.dispose();
  }

  Future<void> _unlockCity(TripCityChapter chapter) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Unlock "${chapter.city}"?',
      content:
          'Re-opens this completed city snapshot so you can edit or add stops.',
      confirmLabel: 'Unlock to edit',
    );
    if (ok != true || !mounted) return;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .unlockCityChapter(chapter.id);
    if (mounted) {
      AscentHaptics.selectionClick();
      setState(() => _viewingCityId = chapter.id);
    }
  }

  TripCityChapter? _selectedChapter(TripItinerary it) {
    if (it.cityChapters.isEmpty) return null;
    final key = _viewingCityId ?? it.activeCityChapter?.id;
    if (key == _kAllCitiesKey) return null;
    return it.cityChapters.where((c) => c.id == key).firstOrNull ??
        it.activeCityChapter;
  }

  String _dayHeaderLabel(DateTime day, DateTime? tripStart) {
    final dateText = DateFormat('d MMM · EEE').format(day);
    if (tripStart == null) return dateText;
    final diff = calendarDays(tripStart, day) + 1;
    if (diff >= 1) return 'Day $diff · $dateText';
    return dateText;
  }

  Future<void> _editEvent(TripEventItem ev) async {
    final titleCtrl = TextEditingController(text: ev.title);
    final venueCtrl = TextEditingController(text: ev.venue ?? '');
    final noteCtrl = TextEditingController(text: ev.note ?? '');
    DateTime? at = ev.at;
    var timed = ev.timed;

    final saved = await showAscentFrostedDialog<TripEventItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AscentDialog(
          title: 'Edit stop',
          contentWidget: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: titleCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  labelText: 'Title',
                ),
                const SizedBox(height: AppSpace.s8),
                AppTextField(
                  controller: venueCtrl,
                  textCapitalization: TextCapitalization.words,
                  labelText: 'Venue / area (optional)',
                ),
                const SizedBox(height: AppSpace.s8),
                AppTextField(
                  controller: noteCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  labelText: 'Note (optional)',
                ),
                const SizedBox(height: AppSpace.s8),
                Row(
                  children: [
                    Expanded(
                      child: TravelQuickChip(
                        label: at == null
                            ? 'Pick date'
                            : DateFormat('d MMM').format(at!),
                        icon: AppIcons.calendarToday,
                        onTap: () async {
                          final now = DateTime.now();
                          final d = await showDatePicker(
                            context: ctx,
                            firstDate: DateTime(now.year - 1),
                            lastDate: DateTime(now.year + 5),
                            initialDate: at ?? now,
                          );
                          if (d != null) {
                            setLocal(() {
                              at = DateTime(
                                d.year,
                                d.month,
                                d.day,
                                at?.hour ?? 10,
                                at?.minute ?? 0,
                              );
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TravelQuickChip(
                        label: timed && at != null
                            ? DateFormat('h:mm a').format(at!)
                            : 'Pick time',
                        icon: AppIcons.schedule,
                        onTap: () async {
                          final base = at ?? DateTime.now();
                          final tm = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay(
                              hour: base.hour,
                              minute: base.minute,
                            ),
                          );
                          if (tm != null) {
                            setLocal(() {
                              timed = true;
                              at = DateTime(
                                base.year,
                                base.month,
                                base.day,
                                tm.hour,
                                tm.minute,
                              );
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            AscentButton.outlined(
              label: 'Cancel',
              compact: true,
              onPressed: () => Navigator.pop(ctx),
            ),
            AscentButton.primary(
              label: 'Save',
              compact: true,
              onPressed: () {
                final title = titleCtrl.text.trim();
                final err = validateTitle(
                  title,
                  field: 'Stop title',
                  maxLen: 120,
                );
                if (err != null) {
                  AscentSnackBar.error(ctx, message: err);
                  return;
                }
                Navigator.pop(
                  ctx,
                  ev.copyWith(
                    title: title,
                    venue: () => venueCtrl.text.trim().isEmpty
                        ? null
                        : venueCtrl.text.trim(),
                    note: () => noteCtrl.text.trim().isEmpty
                        ? null
                        : noteCtrl.text.trim(),
                    at: () => at,
                    timed: timed,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    venueCtrl.dispose();
    noteCtrl.dispose();
    if (saved == null || !mounted) return;
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Save stop changes?',
      content: 'Update "${ev.title}" in your itinerary?',
      confirmLabel: 'Save',
    );
    if (ok != true || !mounted) return;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .updateEvent(saved);
  }

  Future<void> _addEvent() async {
    final title = _eventCtrl.text.trim();
    final err = validateTitle(title, field: 'Stop title', maxLen: 120);
    if (err != null) {
      AscentSnackBar.error(context, message: err);
      return;
    }
    final it = ref.read(tripItineraryProvider(widget.tripId));
    final selected = _selectedChapter(it);
    if (selected?.isReadOnly == true) return;
    _eventCtrl.clear();
    AscentHaptics.lightImpact();
    final targetCityId = selected?.id ?? it.activeCityChapter?.id;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .addEvent(
          TripEventItem(
            id: newUuid(),
            title: title,
            source: 'manual',
            cityId: targetCityId,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    if (!_seededLocal) {
      _seededLocal = true;
      _localCtrl.text = it.localPlanNote;
    }

    final isLive = trip != null && isTripExplicitlyLive(trip, it);
    final isEnded = trip?.ended ?? false;
    final showVisitedTab = isLive || isEnded;
    final activeTab = showVisitedTab ? _tab : _ItineraryTab.plan;

    final hasCities = it.cityChapters.isNotEmpty;
    final selectedKey = _viewingCityId ?? it.activeCityChapter?.id;
    final selectedCity = _selectedChapter(it);
    final isCityLocked = selectedCity?.isReadOnly == true;
    final isAllCities = hasCities && selectedKey == _kAllCitiesKey;

    bool matchesCity(TripEventItem e) {
      if (!hasCities || isAllCities || selectedCity == null) return true;
      if (e.cityId == null) {
        return selectedCity.id == it.activeCityChapter?.id;
      }
      return e.cityId == selectedCity.id;
    }

    final planned = it.events
        .where((e) => !e.isGpsLog && matchesCity(e))
        .toList();
    final visited =
        it.events.where((e) => e.isGpsLog && matchesCity(e)).toList()..sort(
          (a, b) => (b.loggedAt ?? b.at ?? DateTime(0)).compareTo(
            a.loggedAt ?? a.at ?? DateTime(0),
          ),
        );
    final fmtTime = DateFormat('d MMM · h:mm a');
    final fmtClock = DateFormat('h:mm a');

    // Group planned stops chronologically into Day 1 / Day 2 / Unscheduled buckets.
    final datedMap = <DateTime, List<TripEventItem>>{};
    final unscheduled = <TripEventItem>[];
    for (final ev in planned) {
      if (ev.at == null) {
        unscheduled.add(ev);
      } else {
        final dayKey = DateTime(ev.at!.year, ev.at!.month, ev.at!.day);
        datedMap.putIfAbsent(dayKey, () => []).add(ev);
      }
    }
    final sortedDays = datedMap.keys.toList()..sort();
    for (final day in sortedDays) {
      datedMap[day]!.sort((a, b) {
        if (a.timed != b.timed) return a.timed ? -1 : 1;
        return (a.at ?? DateTime(0)).compareTo(b.at ?? DateTime(0));
      });
    }
    final dayGroups = <(String, List<TripEventItem>)>[
      for (final d in sortedDays)
        (_dayHeaderLabel(d, trip?.trip.startDay), datedMap[d]!),
      if (unscheduled.isNotEmpty)
        (sortedDays.isEmpty ? 'Planned stops' : 'Unscheduled', unscheduled),
    ];

    return TravelPageShell(
      eyebrow: trip?.trip.name ?? 'Travel',
      title: activeTab == _ItineraryTab.visited
          ? 'Visited stops'
          : 'Plan & Local',
      scrollable: true,
      trailing: [
        if (activeTab == _ItineraryTab.plan && !isCityLocked)
          TextButton(
            key: const ValueKey('plan_import_btn'),
            onPressed: () => showImportItinerarySheet(
              context,
              ref,
              tripId: widget.tripId,
              tripStart: trip?.trip.startDay,
            ),
            child: Text(
              'Import',
              style: AscentTextStyles.label.copyWith(color: t.action),
            ),
          ),
      ],
      footer: isLive && activeTab == _ItineraryTab.visited && !isCityLocked
          ? AscentButton.primary(
              key: const ValueKey('plan_gps_here_btn'),
              label: "I'm here · Log GPS",
              onPressed: () =>
                  showLogCurrentPlaceSheet(context, ref, tripId: widget.tripId),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),

          // Multi-city switcher rail (Delhi -> Jaipur -> All)
          if (hasCities) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  if (it.cityChapters.length > 1) ...[
                    TravelQuickChip(
                      label: 'All cities',
                      selected: isAllCities,
                      onTap: () =>
                          setState(() => _viewingCityId = _kAllCitiesKey),
                    ),
                    const SizedBox(width: 6),
                  ],
                  for (final ch in it.cityChapters) ...[
                    TravelQuickChip(
                      label: ch.city,
                      icon: ch.isDone
                          ? AppIcons.lock
                          : ch.isActive
                          ? AppIcons.myLocation
                          : AppIcons.mapPin,
                      selected: !isAllCities && selectedCity?.id == ch.id,
                      onTap: () => setState(() => _viewingCityId = ch.id),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s10),
          ],

          // Read-only locked snapshot banner for completed cities
          if (isCityLocked && selectedCity != null) ...[
            TravelWhiteCard(
              tinted: true,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s12,
                vertical: AppSpace.s10,
              ),
              child: Row(
                children: [
                  Icon(AppIcons.lock, size: 16, color: t.success),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${selectedCity.city} saved & locked · read-only record',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('plan_unlock_city_btn'),
                    onPressed: () => _unlockCity(selectedCity),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(44, 34),
                    ),
                    child: Text(
                      'Unlock',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s10),
          ],

          if (showVisitedTab) ...[
            AscentSegmentedControl<_ItineraryTab>(
              selected: activeTab,
              onChanged: (v) {
                AscentHaptics.selectionClick();
                setState(() => _tab = v);
              },
              segments: [
                AscentSegment(
                  value: _ItineraryTab.plan,
                  label: 'Plan (${planned.length})',
                ),
                AscentSegment(
                  value: _ItineraryTab.visited,
                  label: 'Visited (${visited.length})',
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s12),
          ],

          if (activeTab == _ItineraryTab.plan) ...[
            if (!isCityLocked && !it.isQuickOuting) ...[
              const TravelSectionLabel(label: 'Local arrival rides'),
              const SizedBox(height: AppSpace.s8),
              TravelWhiteCard(
                padding: const EdgeInsets.all(AppSpace.s14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppTextField(
                      controller: _localCtrl,
                      hintText: 'e.g. Airport express, ride-share pickup',
                      onSubmitted: (v) =>
                          notifier.setLocalTransit(note: v.trim()),
                    ),
                    const SizedBox(height: AppSpace.s8),
                    Wrap(
                      spacing: AppSpace.s6,
                      runSpacing: AppSpace.s6,
                      children: [
                        for (final mode in _kLocalModes)
                          TravelQuickChip(
                            label: mode,
                            selected: _localCtrl.text.toLowerCase().contains(
                              mode.toLowerCase(),
                            ),
                            onTap: () {
                              final cur = _localCtrl.text.trim();
                              final next = cur.isEmpty ? mode : '$cur, $mode';
                              _localCtrl.text = next;
                              notifier.setLocalTransit(note: next);
                              setState(() {});
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.s6),
                    TravelSwitchRow(
                      title: 'Arrival-day ride check-in',
                      subtitle: 'Gentle nudge on arrival to log local fares.',
                      value: it.remindOnArrival,
                      onChanged: (v) =>
                          notifier.setLocalTransit(remindOnArrival: v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.s18),
            ],
            TravelSectionLabel(
              label: selectedCity != null
                  ? '${selectedCity.city} · ${it.purpose.scheduleLabel}'
                  : it.purpose.scheduleLabel,
              trailing: Text(
                '${planned.length} saved',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
            if (!isCityLocked) ...[
              const SizedBox(height: AppSpace.s8),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _eventCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      hintText: selectedCity != null
                          ? 'Add a stop in ${selectedCity.city}'
                          : 'Add a stop, meeting, or event',
                      onSubmitted: (_) => _addEvent(),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                  IconButton.filled(
                    onPressed: _addEvent,
                    icon: const Icon(AppIcons.add),
                    style: IconButton.styleFrom(
                      backgroundColor: t.action,
                      foregroundColor: t.onAction,
                      minimumSize: const Size(44, 44),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpace.s12),
            if (planned.isEmpty) ...[
              if (isCityLocked)
                TravelWhiteCard(
                  tinted: true,
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Text(
                    'No stops recorded for ${selectedCity?.city ?? 'this city'}.',
                    textAlign: TextAlign.center,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                )
              else
                TravelWhiteCard(
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: t.actionTint,
                              borderRadius: AppGeometry.roundedr10,
                            ),
                            child: Icon(
                              AppIcons.chatText,
                              size: 18,
                              color: t.action,
                            ),
                          ),
                          const SizedBox(width: AppSpace.s10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Paste a WhatsApp itinerary',
                                  style: AscentTextStyles.label.copyWith(
                                    color: t.label,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Automatically extracts days, times & venues offline.',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.s12),
                      Container(
                        padding: const EdgeInsets.all(AppSpace.s12),
                        decoration: BoxDecoration(
                          color: tr.wash,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: tr.line),
                        ),
                        child: Text(
                          'Example:\nDay 1:\n10:00 AM - Check-in @ City Hotel\n6:30 PM - Dinner @ Riverside Cafe',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpace.s12),
                      AscentButton.primary(
                        label: 'Import from WhatsApp',
                        onPressed: () => showImportItinerarySheet(
                          context,
                          ref,
                          tripId: widget.tripId,
                          tripStart: trip?.trip.startDay,
                        ),
                      ),
                    ],
                  ),
                ),
            ] else ...[
              if (dayGroups.length >= 2) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      TravelQuickChip(
                        label: 'All days',
                        selected: _selectedDayIndex == null,
                        onTap: () => setState(() => _selectedDayIndex = null),
                      ),
                      const SizedBox(width: 6),
                      for (final (idx, group) in dayGroups.indexed) ...[
                        TravelQuickChip(
                          label: group.$1.split(' · ').first,
                          selected: _selectedDayIndex == idx,
                          onTap: () => setState(() => _selectedDayIndex = idx),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.s12),
              ],
              for (final (gIdx, group) in dayGroups.indexed)
                if (_selectedDayIndex == null || _selectedDayIndex == gIdx) ...[
                  if (gIdx > 0 && _selectedDayIndex == null)
                    const SizedBox(height: AppSpace.s14),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: isCityLocked ? t.success : t.action,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: (isCityLocked ? t.success : t.action)
                                    .withValues(alpha: 0.28),
                                blurRadius: 6,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            group.$1.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: isCityLocked ? t.success : t.action,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tr.wash,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${group.$2.length} ${group.$2.length == 1 ? 'stop' : 'stops'}',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Polarsteps-style connected vertical route rail beside cards.
                  for (final (i, ev) in group.$2.indexed)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 24,
                            child: Column(
                              children: [
                                Container(
                                  width: 2,
                                  height: 18,
                                  color: i == 0
                                      ? t.action.withValues(alpha: 0)
                                      : (isCityLocked ? t.success : t.action)
                                            .withValues(alpha: 0.28),
                                ),
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: ev.done || isCityLocked
                                        ? t.success
                                        : tr.card,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: ev.done || isCityLocked
                                          ? t.success
                                          : t.action,
                                      width: 2.2,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    width: 2,
                                    color: i == group.$2.length - 1
                                        ? t.action.withValues(alpha: 0)
                                        : (isCityLocked ? t.success : t.action)
                                              .withValues(alpha: 0.28),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: i == group.$2.length - 1
                                    ? 0
                                    : AppSpace.s8,
                              ),
                              child: TravelWhiteCard(
                                tinted: isCityLocked,
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppSpace.s2,
                                ),
                                child: _EventRow(
                                  event: ev,
                                  timeLabel: ev.timed && ev.at != null
                                      ? fmtClock.format(ev.at!)
                                      : null,
                                  subtitle: [
                                    if (isAllCities && ev.cityId != null)
                                      it.cityChapters
                                              .where((c) => c.id == ev.cityId)
                                              .firstOrNull
                                              ?.city ??
                                          '',
                                    if ((ev.venue ?? '').trim().isNotEmpty)
                                      ev.venue!.trim(),
                                    if ((ev.note ?? '').trim().isNotEmpty)
                                      ev.note!.trim(),
                                    if (ev.isImported) 'Imported',
                                  ].where((s) => s.isNotEmpty).join(' · '),
                                  isGps: false,
                                  readOnly: isCityLocked,
                                  onToggle: isCityLocked
                                      ? null
                                      : () {
                                          AscentHaptics.lightImpact();
                                          notifier.toggleEventDone(ev.id);
                                        },
                                  onEdit: isCityLocked
                                      ? null
                                      : () => _editEvent(ev),
                                  onMaps: (ev.venue ?? ev.title).trim().isEmpty
                                      ? null
                                      : () => openMaps(
                                          context,
                                          ref,
                                          search: ev.venue ?? ev.title,
                                        ),
                                  onDelete: isCityLocked
                                      ? null
                                      : () async {
                                          final ok = await AscentDialog.confirm(
                                            context: context,
                                            title: 'Delete stop?',
                                            content:
                                                'Remove "${ev.title}" from your plan?',
                                            confirmLabel: 'Delete',
                                            isDestructive: true,
                                          );
                                          if (ok != true || !context.mounted) {
                                            return;
                                          }
                                          final backup = ev;
                                          await notifier.removeEvent(ev.id);
                                          if (!context.mounted) return;
                                          AscentSnackBar.undo(
                                            context,
                                            message:
                                                'Removed "${backup.title}".',
                                            onUndo: () =>
                                                notifier.restoreEvent(backup),
                                          );
                                        },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
            ],
          ] else ...[
            if (visited.isEmpty)
              TravelWhiteCard(
                tinted: true,
                padding: const EdgeInsets.all(AppSpace.s20),
                child: Text(
                  isLive
                      ? "Tap \"I'm here\" below to drop your first GPS stop."
                      : 'No live stops were logged on this trip.',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.body.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              )
            else
              TravelWhiteCard(
                tinted: isCityLocked,
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
                child: Column(
                  children: [
                    for (final (i, ev) in visited.indexed) ...[
                      if (i > 0) Divider(height: 1, color: tr.line),
                      _EventRow(
                        event: ev,
                        subtitle: [
                          if ((ev.loggedAt ?? ev.at) != null)
                            fmtTime.format(ev.loggedAt ?? ev.at!),
                          if (ev.lat != null && ev.lon != null) 'GPS pin',
                          if ((ev.note ?? '').trim().isNotEmpty)
                            ev.note!.trim(),
                        ].join(' · '),
                        isGps: true,
                        readOnly: isCityLocked,
                        onMaps: () => openMaps(
                          context,
                          ref,
                          search: (ev.lat != null && ev.lon != null)
                              ? '${ev.lat},${ev.lon}'
                              : ev.title,
                        ),
                        onDelete: isCityLocked
                            ? null
                            : () async {
                                final ok = await AscentDialog.confirm(
                                  context: context,
                                  title: 'Delete stop?',
                                  content:
                                      'Remove "${ev.title}" from your plan?',
                                  confirmLabel: 'Delete',
                                  isDestructive: true,
                                );
                                if (ok != true || !context.mounted) return;
                                final backup = ev;
                                await notifier.removeEvent(ev.id);
                                if (!context.mounted) return;
                                AscentSnackBar.undo(
                                  context,
                                  message: 'Removed "${backup.title}".',
                                  onUndo: () => notifier.restoreEvent(backup),
                                );
                              },
                      ),
                    ],
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpace.s20),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.event,
    required this.subtitle,
    required this.isGps,
    this.timeLabel,
    this.readOnly = false,
    this.onToggle,
    this.onEdit,
    this.onMaps,
    this.onDelete,
  });

  final TripEventItem event;
  final String subtitle;
  final bool isGps;
  final String? timeLabel;
  final bool readOnly;
  final VoidCallback? onToggle;
  final VoidCallback? onEdit;
  final VoidCallback? onMaps;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: readOnly ? onMaps : (onToggle ?? onMaps),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s12,
          vertical: 10,
        ),
        child: Row(
          children: [
            Icon(
              isGps
                  ? AppIcons.place
                  : event.done
                  ? AppIcons.checkCircle
                  : AppIcons.radioButtonUnchecked,
              size: 20,
              color: isGps || event.done ? t.success : t.labelTertiary,
            ),
            const SizedBox(width: AppSpace.s10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(
                      color: !isGps && event.done ? t.labelTertiary : t.label,
                      decoration: !isGps && event.done
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  if (timeLabel != null || subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (timeLabel != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: t.actionTint,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                timeLabel!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  fontSize: 10.5,
                                  color: t.action,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (onEdit != null)
              IconButton(
                tooltip: 'Edit',
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(4),
                icon: Icon(AppIcons.edit, size: 16, color: t.labelSecondary),
                onPressed: onEdit,
              ),
            if (onMaps != null)
              IconButton(
                tooltip: 'Open in Maps',
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(4),
                icon: Icon(AppIcons.mapPin, size: 16, color: t.action),
                onPressed: onMaps,
              ),
            if (onDelete != null)
              IconButton(
                tooltip: 'Delete',
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(4),
                icon: Icon(
                  AppIcons.deleteOutline,
                  size: 16,
                  color: t.labelTertiary,
                ),
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
  }
}
