import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/here_locator.dart';
import '../../../core/travel/itinerary_parser.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/utils/uuid.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_card.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'travel_chrome.dart';

/// Opens a centered panel to paste a WhatsApp message / plain-text itinerary,
/// parses it offline into editable day-by-day rows, and **appends** selected
/// non-duplicate items into the trip's Planned Itinerary.
Future<void> showImportItinerarySheet(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
  required DateTime? tripStart,
}) async {
  final it = ref.read(tripItineraryProvider(tripId));
  final existingTitles = [
    for (final e in it.events)
      if (!e.isGpsLog) e.title,
  ];
  final chosen = await showAscentSheet<List<ParsedItineraryItem>>(
    context: context,
    builder: (_) => _ImportItineraryPanel(
      tripStart: tripStart,
      existingTitles: existingTitles,
    ),
  );
  if (chosen == null || chosen.isEmpty) return;
  final notifier = ref.read(tripItineraryProvider(tripId).notifier);
  for (final item in chosen) {
    await notifier.addEvent(
      TripEventItem(
        id: newUuid(),
        title: item.title,
        at: item.at,
        timed: item.timed,
        venue: item.venue,
        source: 'imported',
      ),
    );
  }
  if (!context.mounted) return;
  AscentHaptics.mediumImpact();
  AscentSnackBar.show(
    context,
    message:
        'Added ${chosen.length} ${chosen.length == 1 ? 'stop' : 'stops'} to Plan.',
  );
}

class _ImportItineraryPanel extends StatefulWidget {
  const _ImportItineraryPanel({
    required this.tripStart,
    required this.existingTitles,
  });

  final DateTime? tripStart;
  final List<String> existingTitles;

  @override
  State<_ImportItineraryPanel> createState() => _ImportItineraryPanelState();
}

class _ImportItineraryPanelState extends State<_ImportItineraryPanel> {
  final _textCtrl = TextEditingController();
  List<ParsedItineraryItem>? _preview;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _parse() {
    final parsed = parseItineraryText(
      _textCtrl.text,
      tripStart: widget.tripStart,
      existingTitles: widget.existingTitles,
    );
    if (parsed.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'Could not find any itinerary lines to import.',
      );
      return;
    }
    AscentHaptics.selectionClick();
    setState(() => _preview = parsed);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final preview = _preview;
    final fmtDay = DateFormat('d MMM');
    final fmtTime = DateFormat('h:mm a');

    if (preview == null) {
      return Padding(
        padding: const EdgeInsets.all(AppSpace.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Import itinerary',
              style: AscentTextStyles.cardTitle.copyWith(color: t.label),
            ),
            const SizedBox(height: 4),
            Text(
              'Paste a WhatsApp message or text list. Everything is read offline and previewed before saving.',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: AppSpace.s12),
            AppTextField(
              controller: _textCtrl,
              maxLines: 6,
              minLines: 4,
              hintText:
                  'Day 1 (18 Dec)\n11:00 AM - Haldi at Taj Palace\n8:00 PM - Dinner',
            ),
            const SizedBox(height: AppSpace.s16),
            AscentButton.primary(label: 'Read plan', onPressed: _parse),
          ],
        ),
      );
    }

    final selectedCount = preview.where((p) => p.selected).length;
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Preview (${preview.length})',
                  style: AscentTextStyles.cardTitle.copyWith(color: t.label),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _preview = null),
                child: const Text('Edit text'),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: preview.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: t.separator),
              itemBuilder: (_, i) {
                final item = preview[i];
                final meta = [
                  if (item.at != null) fmtDay.format(item.at!),
                  if (item.timed && item.at != null) fmtTime.format(item.at!),
                  if (item.isDuplicate) 'Already in plan',
                ].join(' · ');
                return CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: item.selected,
                  title: Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(
                      color: item.isDuplicate ? t.labelTertiary : t.label,
                    ),
                  ),
                  subtitle: meta.isEmpty
                      ? null
                      : Text(
                          meta,
                          style: AscentTextStyles.meta.copyWith(
                            color: item.isDuplicate
                                ? t.warning
                                : t.labelSecondary,
                          ),
                        ),
                  onChanged: (v) => setState(() {
                    preview[i] = item.copyWith(selected: v == true);
                  }),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          AscentButton.primary(
            label: selectedCount == 0
                ? 'Nothing selected'
                : 'Import $selectedCount ${selectedCount == 1 ? 'stop' : 'stops'}',
            onPressed: selectedCount == 0
                ? null
                : () => Navigator.of(
                    context,
                  ).pop(preview.where((p) => p.selected).toList()),
          ),
        ],
      ),
    );
  }
}

/// Live-only 1-tap GPS capture (`📍 I'm here`):
/// Reads **1** GPS fix via [hereLocatorProvider], stops GPS immediately, lets
/// the user confirm/edit the place name & note, saves to the **Visited** tab,
/// and automatically marks a matching planned item **Done ✓** if found!
Future<void> showLogCurrentPlaceSheet(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
}) async {
  final saved = await showAscentSheet<TripEventItem>(
    context: context,
    builder: (_) => _LogCurrentPlacePanel(tripId: tripId),
  );
  if (saved == null) return;
  final notifier = ref.read(tripItineraryProvider(tripId).notifier);
  await notifier.addEvent(saved);

  // Smart link: mark any matching open planned item Done instead of clutter.
  final current = ref.read(tripItineraryProvider(tripId));
  final savedLower = saved.title.toLowerCase();
  String? matchedTitle;
  for (final ev in current.events) {
    if (ev.id == saved.id || ev.isGpsLog || ev.done) continue;
    final evLower = ev.title.toLowerCase();
    final venueLower = (ev.venue ?? '').toLowerCase();
    if ((evLower.length >= 3 && savedLower.contains(evLower)) ||
        (savedLower.length >= 3 && evLower.contains(savedLower)) ||
        (venueLower.length >= 3 && savedLower.contains(venueLower))) {
      await notifier.toggleEventDone(ev.id);
      matchedTitle = ev.title;
      break;
    }
  }
  if (!context.mounted) return;
  AscentHaptics.mediumImpact();
  AscentSnackBar.show(
    context,
    message: matchedTitle != null
        ? 'Added to Visited & ticked "$matchedTitle" done.'
        : 'Added "${saved.title}" to Visited.',
  );
}

class _LogCurrentPlacePanel extends ConsumerStatefulWidget {
  const _LogCurrentPlacePanel({required this.tripId});
  final String tripId;

  @override
  ConsumerState<_LogCurrentPlacePanel> createState() =>
      _LogCurrentPlacePanelState();
}

class _LogCurrentPlacePanelState extends ConsumerState<_LogCurrentPlacePanel> {
  final _nameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _locating = true;
  HereResult? _result;

  @override
  void initState() {
    super.initState();
    _locateOnce();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _locateOnce() async {
    final res = await ref.read(hereLocatorProvider).locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _result = res;
      if (res.guesses.isNotEmpty) {
        _nameCtrl.text = res.guesses.first.name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final timeText = DateFormat('d MMM · h:mm a').format(now);
    final res = _result;

    if (_locating) {
      return Padding(
        padding: const EdgeInsets.all(AppSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(radius: 14),
            const SizedBox(height: AppSpace.s12),
            Text(
              'Reading your location once…',
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
            const SizedBox(height: 4),
            Text(
              'GPS turns off right after saving.',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ],
        ),
      );
    }

    final statusNote = switch (res?.problem) {
      HereProblem.permissionDenied =>
        'Location permission denied — type the place name manually.',
      HereProblem.locationOff =>
        'GPS is turned off — type the place name manually.',
      HereProblem.noFix =>
        'Could not get a GPS fix right now — type the place name manually.',
      null =>
        res?.fix != null && res!.guesses.isEmpty
            ? 'GPS pin saved offline — type a name for this spot.'
            : 'Exact pin captured · GPS is now off.',
    };

    return Padding(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                res?.found == true ? AppIcons.place : AppIcons.edit,
                color: res?.found == true ? t.success : t.action,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Log current spot',
                  style: AscentTextStyles.cardTitle.copyWith(color: t.label),
                ),
              ),
              TravelTag(label: timeText),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            statusNote,
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            labelText: 'Place name',
            hintText: 'e.g. Connaught Place, Taj Palace',
          ),
          if (res != null && res.guesses.length > 1) ...[
            const SizedBox(height: AppSpace.s8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final g in res.guesses.take(3))
                  ActionChip(
                    label: Text(g.name),
                    onPressed: () => setState(() => _nameCtrl.text = g.name),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.s10),
          AppTextField(
            controller: _noteCtrl,
            labelText: 'Quick note (optional)',
            hintText: 'e.g. Met Rohan, great chai here',
          ),
          if (res?.fix != null) ...[
            const SizedBox(height: AppSpace.s8),
            AscentCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s12,
                vertical: 8,
              ),
              child: Text(
                'GPS attached privately (never included in shared recaps).',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            label: 'Save to Visited',
            onPressed: () {
              final title = _nameCtrl.text.trim();
              if (title.isEmpty) {
                AscentSnackBar.show(
                  context,
                  message: 'Enter a place name first.',
                );
                return;
              }
              Navigator.of(context).pop(
                TripEventItem(
                  id: newUuid(),
                  title: title,
                  note: _noteCtrl.text.trim().isEmpty
                      ? null
                      : _noteCtrl.text.trim(),
                  source: 'gps',
                  lat: res?.fix?.lat,
                  lon: res?.fix?.lon,
                  loggedAt: now,
                  at: now,
                  timed: true,
                  done: true,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
