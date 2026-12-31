import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/notifications/travel_checklist_alerts.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/utils/uuid.dart';
import '../../../core/validation/input_validators.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'travel_chrome.dart';

const _kMissingKey = '__missing__';
const _kBeforeKey = '__before__';
const _kPackKey = '__pack__';
const _kAllCityScope = '__all_cities__';

enum _ItemFilter { all, open, done }

const _kBeforeEssentials = [
  'Confirm check-in',
  'Book airport ride',
  'Offline maps',
  'Carry physical ID',
  'Bank travel note',
  'Share trip plan',
];

const _kPackEssentials = [
  'Charger',
  'Power bank',
  'Headphones',
  'Water bottle',
  'Toiletries',
  'Umbrella',
  'Sunglasses',
  'Medications',
];

const _kSuggestedListNames = [
  'Shopping',
  'Work gear',
  'Cabin bag',
  'Documents',
  'Snacks',
];

/// Pure Apple-white Multi-Checklist workspace (`/travel/checklist?id=&tab=`):
/// - Create, rename & delete **multiple checklists** per trip (zero Drift migrations).
/// - Dedicated **`Missing`** roll-up tab gathering every open item & skipped
///   setup booking across ALL lists.
/// - **Share** any single checklist or all checklists as clean text (zero PNRs/IDs).
/// - Compact, tighter typography + live Search (at 6+ items) + `All | Open | Done`
///   filter + collapsible Completed section so 50–100+ items stay effortless.
/// - Confirmation dialogs before editing, renaming, or deleting items/lists.
class TripChecklistScreen extends ConsumerStatefulWidget {
  const TripChecklistScreen({super.key, required this.tripId, this.initialTab});

  final String tripId;
  final String? initialTab;

  @override
  ConsumerState<TripChecklistScreen> createState() =>
      _TripChecklistScreenState();
}

class _TripChecklistScreenState extends ConsumerState<TripChecklistScreen> {
  final _input = TextEditingController();
  final _searchCtrl = TextEditingController();
  late String _activeListKey = widget.initialTab == 'pack'
      ? _kPackKey
      : widget.initialTab == 'missing'
      ? _kMissingKey
      : _kBeforeKey;
  _ItemFilter _filter = _ItemFilter.all;
  String _query = '';
  bool _doneCollapsed = true;
  String _cityScopeId = _kAllCityScope;

  @override
  void dispose() {
    _input.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _unlockCity(TripCityChapter chapter) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Unlock "${chapter.city}"?',
      content:
          'Re-opens this completed city snapshot so you can edit or check items.',
      confirmLabel: 'Unlock to edit',
    );
    if (ok != true || !mounted) return;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .unlockCityChapter(chapter.id);
    if (mounted) AscentHaptics.selectionClick();
  }

  String _listNameForKey(String key, List<TripCustomList> customLists) {
    if (key == _kMissingKey) return 'Missing items';
    if (key == _kBeforeKey) return 'Before trip';
    if (key == _kPackKey) return 'Packing';
    return customLists.where((l) => l.id == key).firstOrNull?.name ??
        'Checklist';
  }

  String _itemListTag(TripPrepItem p, List<TripCustomList> customLists) {
    if (p.listId != null) {
      return customLists.where((l) => l.id == p.listId).firstOrNull?.name ??
          'List';
    }
    return isPackTimingItem(p) ? 'Pack' : 'Before';
  }

  Future<void> _add([String? preset]) async {
    final title = (preset ?? _input.text).trim();
    final err = validateTitle(title, field: 'Checklist item', maxLen: 80);
    if (err != null) {
      if (preset == null) AscentSnackBar.error(context, message: err);
      return;
    }
    final it = ref.read(tripItineraryProvider(widget.tripId));
    final scopedChapter = _cityScopeId == _kAllCityScope
        ? null
        : it.cityChapters.where((c) => c.id == _cityScopeId).firstOrNull;
    if (scopedChapter?.isReadOnly == true) return;
    if (preset == null) _input.clear();
    AscentHaptics.lightImpact();

    final isPackKey = _activeListKey == _kPackKey;
    final customMatch = it.customLists
        .where((l) => l.id == _activeListKey)
        .firstOrNull;
    final isCustom = customMatch != null;
    final usePackTiming = isPackKey || (customMatch?.isPackList ?? false);

    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .addPrepItem(
          TripPrepItem(
            id: newUuid(),
            title: title,
            category: usePackTiming
                ? TripPrepCategory.carry
                : TripPrepCategory.buy,
            timing: usePackTiming
                ? TripPrepTiming.nightBefore
                : TripPrepTiming.now,
            listId: isCustom ? customMatch.id : null,
            cityId: scopedChapter?.id,
          ),
        );
    TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
  }

  Future<void> _createNewList() async {
    final ctrl = TextEditingController();
    var isPack = false;
    String? errorText;
    final existingNames = [
      'Before',
      'Before trip',
      'Pack',
      'Packing',
      'Missing',
      ...ref
          .read(tripItineraryProvider(widget.tripId))
          .customLists
          .map((l) => l.name),
    ];
    final created = await showAscentFrostedDialog<TripCustomList>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final t = ctx.tokens;
          return AscentDialog(
            title: 'New checklist',
            contentWidget: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: ctrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  labelText: 'List name',
                  hintText: 'e.g. Shopping, Work gear',
                  onChanged: (_) => setLocal(() => errorText = null),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    errorText!,
                    style: AscentTextStyles.meta.copyWith(color: t.danger),
                  ),
                ],
                // Live typeahead suggestions shown ONLY while typing.
                if (ctrl.text.trim().isNotEmpty) ...[
                  Builder(
                    builder: (_) {
                      final q = ctrl.text.trim().toLowerCase();
                      final matches = _kSuggestedListNames
                          .where(
                            (n) =>
                                n.toLowerCase().contains(q) &&
                                n.toLowerCase() != q,
                          )
                          .take(4)
                          .toList();
                      if (matches.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          decoration: BoxDecoration(
                            color: t.recessed.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: t.separator),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < matches.length; i++) ...[
                                if (i > 0)
                                  Divider(height: 1, color: t.separator),
                                InkWell(
                                  onTap: () => setLocal(() {
                                    ctrl.text = matches[i];
                                    ctrl.selection = TextSelection.collapsed(
                                      offset: matches[i].length,
                                    );
                                    errorText = null;
                                  }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        matches[i],
                                        style: AscentTextStyles.body.copyWith(
                                          color: t.label,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: AppSpace.s8),
                TravelSwitchRow(
                  title: 'Packing list timing',
                  subtitle: 'Reminds day before departure.',
                  value: isPack,
                  onChanged: (v) => setLocal(() => isPack = v),
                ),
              ],
            ),
            actions: [
              AscentButton.outlined(
                label: 'Cancel',
                compact: true,
                onPressed: () => Navigator.pop(ctx),
              ),
              AscentButton.primary(
                label: 'Create list',
                compact: true,
                onPressed: () {
                  final n = ctrl.text.trim();
                  final err =
                      validateTitle(n, field: 'List name', maxLen: 30) ??
                      validateUniqueName(n, existingNames, field: 'List');
                  if (err != null) {
                    setLocal(() => errorText = err);
                    return;
                  }
                  Navigator.pop(
                    ctx,
                    TripCustomList(id: newUuid(), name: n, isPackList: isPack),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    if (created == null || !mounted) return;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .addCustomList(created);
    setState(() => _activeListKey = created.id);
    AscentHaptics.lightImpact();
    if (mounted) {
      AscentSnackBar.show(context, message: 'Created "${created.name}".');
    }
  }

  Future<void> _renameCustomList(TripCustomList list) async {
    final ctrl = TextEditingController(text: list.name);
    final newName = await showAscentFrostedDialog<String>(
      context: context,
      builder: (ctx) => AscentDialog(
        title: 'Rename checklist',
        contentWidget: AppTextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          labelText: 'List name',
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
              final n = ctrl.text.trim();
              if (n.isNotEmpty) Navigator.pop(ctx, n);
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName == list.name || !mounted) return;
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Save new name?',
      content: 'Rename "${list.name}" to "$newName"?',
      confirmLabel: 'Rename',
    );
    if (ok != true || !mounted) return;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .renameCustomList(list.id, newName);
  }

  Future<void> _deleteCustomList(TripCustomList list) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Delete "${list.name}"?',
      content:
          'All items inside this checklist will be removed. You can undo right after.',
      confirmLabel: 'Delete list',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    final removedItems = await notifier.removeCustomList(list.id);
    if (mounted) setState(() => _activeListKey = _kBeforeKey);
    TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Deleted "${list.name}".',
      onUndo: () async {
        await notifier.restoreCustomList(list, removedItems);
        if (mounted) setState(() => _activeListKey = list.id);
      },
    );
  }

  Future<void> _editItem(
    TripPrepItem item,
    List<TripCustomList> customLists,
  ) async {
    final ctrl = TextEditingController(text: item.title);
    String targetKey =
        item.listId ?? (isPackTimingItem(item) ? _kPackKey : _kBeforeKey);
    final updated = await showAscentFrostedDialog<(String, String)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AscentDialog(
          title: 'Edit item',
          contentWidget: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                labelText: 'Item',
              ),
              const SizedBox(height: AppSpace.s10),
              Text(
                'Checklist',
                style: AscentTextStyles.meta.copyWith(
                  color: ctx.tokens.labelSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  TravelQuickChip(
                    label: 'Before',
                    selected: targetKey == _kBeforeKey,
                    onTap: () => setLocal(() => targetKey = _kBeforeKey),
                  ),
                  TravelQuickChip(
                    label: 'Pack',
                    selected: targetKey == _kPackKey,
                    onTap: () => setLocal(() => targetKey = _kPackKey),
                  ),
                  for (final cl in customLists)
                    TravelQuickChip(
                      label: cl.name,
                      selected: targetKey == cl.id,
                      onTap: () => setLocal(() => targetKey = cl.id),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            AscentButton.outlined(
              label: 'Cancel',
              compact: true,
              onPressed: () => Navigator.pop(ctx),
            ),
            AscentButton.primary(
              label: 'Update',
              compact: true,
              onPressed: () {
                final t = ctrl.text.trim();
                if (t.isNotEmpty) Navigator.pop(ctx, (t, targetKey));
              },
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (updated == null || !mounted) return;
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Save changes?',
      content: 'Update "${item.title}" to "${updated.$1}"?',
      confirmLabel: 'Save',
    );
    if (ok != true || !mounted) return;

    final nextKey = updated.$2;
    final customMatch = customLists.where((l) => l.id == nextKey).firstOrNull;
    final usePack = nextKey == _kPackKey || (customMatch?.isPackList ?? false);

    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .updatePrepItem(
          item.copyWith(
            title: updated.$1,
            timing: usePack ? TripPrepTiming.nightBefore : TripPrepTiming.now,
            category: usePack ? TripPrepCategory.carry : TripPrepCategory.buy,
            listId: () => customMatch?.id,
          ),
        );
    TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
  }

  Future<void> _confirmDeleteItem(TripPrepItem item) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Delete item?',
      content: 'Remove "${item.title}" from your checklist?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    await notifier.removePrepItem(item.id);
    TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Removed "${item.title}".',
      onUndo: () => notifier.restorePrepItem(item),
    );
  }

  void _shareChecklists({
    required String tripName,
    required TripItinerary it,
    required List<TripPendingItem> skippedItems,
    required List<TripPrepItem> activeItems,
  }) {
    final listLabel = _listNameForKey(_activeListKey, it.customLists);
    final lines = <String>[
      '$tripName — $listLabel',
      if (_activeListKey == _kMissingKey && skippedItems.isNotEmpty) ...[
        '',
        'Pending setup:',
        for (final s in skippedItems) '[ ] ${s.title}',
      ],
      if (activeItems.isNotEmpty) ...[
        '',
        for (final p in activeItems)
          '${p.done ? '[x]' : '[ ]'} ${p.title}'
              '${_activeListKey == _kMissingKey ? ' (${_itemListTag(p, it.customLists)})' : ''}',
      ],
      if (activeItems.isEmpty && skippedItems.isEmpty) 'All items complete!',
      '',
      'Shared via Ascent Travel (no PNRs or private IDs included).',
    ];
    SharePlus.instance.share(ShareParams(text: lines.join('\n')));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    final bookings =
        ref.watch(tripBookingsProvider(widget.tripId)).value ?? const [];
    final doses = ref.watch(tripDosesProvider(widget.tripId)).value ?? (0, 0);
    final now = DateTime.now();

    // Guard if active custom list was removed externally.
    final customMatch = it.customLists
        .where((l) => l.id == _activeListKey)
        .firstOrNull;
    if (_activeListKey != _kMissingKey &&
        _activeListKey != _kBeforeKey &&
        _activeListKey != _kPackKey &&
        customMatch == null) {
      _activeListKey = _kBeforeKey;
    }

    // Multi-city scope filtering (only active when 2+ city chapters exist).
    final hasMultiCity = it.cityChapters.length > 1;
    final scopedChapter = hasMultiCity && _cityScopeId != _kAllCityScope
        ? it.cityChapters.where((c) => c.id == _cityScopeId).firstOrNull
        : null;
    if (hasMultiCity &&
        _cityScopeId != _kAllCityScope &&
        scopedChapter == null) {
      _cityScopeId = _kAllCityScope;
    }
    final isScopeLocked = scopedChapter?.isReadOnly == true;
    bool matchesCity(TripPrepItem p) =>
        scopedChapter == null || p.cityId == scopedChapter.id;

    final summary = trip == null
        ? null
        : computeTripPendingSummary(
            trip: trip,
            it: it,
            bookings: bookings,
            now: now,
          );
    final dep = trip == null ? null : earliestDepartureDate(trip, bookings);
    final packingOpen = summary?.packingUnlocked ?? false;
    final skippedItems = (summary?.items ?? const [])
        .where((x) => !x.isPrep && !x.isPack)
        .toList();

    final scopedPrep = it.prepItems.where(matchesCity).toList();
    final beforeItems = scopedPrep
        .where((p) => p.listId == null && !isPackTimingItem(p))
        .toList();
    final packItems = scopedPrep
        .where((p) => p.listId == null && isPackTimingItem(p))
        .toList();
    final allOpenPrep = scopedPrep.where((p) => !p.done).toList();
    final totalMissingCount =
        (scopedChapter == null ? skippedItems.length : 0) + allOpenPrep.length;

    final rawActiveList = switch (_activeListKey) {
      _kMissingKey => allOpenPrep,
      _kBeforeKey => beforeItems,
      _kPackKey => packItems,
      _ => scopedPrep.where((p) => p.listId == _activeListKey).toList(),
    };

    // Care medicine pack nudge when Ascent Care has doses on trip dates.
    final hasMedItem = it.prepItems.any(
      (p) =>
          p.title.toLowerCase().contains('med') ||
          p.title.toLowerCase().contains('tablet') ||
          p.title.toLowerCase().contains('dose'),
    );
    final tripDays = (trip?.trip.startDay != null && trip?.trip.endDay != null)
        ? (calendarDays(trip!.trip.startDay!, trip.trip.endDay!) + 1).clamp(
            1,
            365,
          )
        : 1;
    final showMedsNudge =
        doses.$2 > 0 &&
        !hasMedItem &&
        !isScopeLocked &&
        !it.dismissedSuggestions.contains('__care_meds__') &&
        (_activeListKey == _kPackKey || _activeListKey == _kBeforeKey);

    // Apply search + compact filter.
    final q = _query.trim().toLowerCase();
    final filtered = rawActiveList.where((p) {
      if (_activeListKey != _kMissingKey) {
        if (_filter == _ItemFilter.open && p.done) return false;
        if (_filter == _ItemFilter.done && !p.done) return false;
      }
      if (q.isNotEmpty && !p.title.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    final openItems = filtered.where((p) => !p.done).toList();
    final doneItems = filtered.where((p) => p.done).toList();
    final showSearch = rawActiveList.length >= 6;

    final totalAll = skippedItems.length + it.prepItems.length;
    final doneAll = it.prepItems.where((p) => p.done).length;
    final progress = totalAll == 0 ? 1.0 : doneAll / totalAll;

    final suggestion = _activeListKey == _kMissingKey
        ? null
        : nextPrepSuggestion(
            purpose: it.purpose,
            scope: it.scope,
            stage: resolveTripStage(
              startDay: trip?.trip.startDay,
              endDay: trip?.trip.endDay,
              startedAt: it.startedAt,
              endedAt: trip?.trip.endedAt,
              now: now,
            ),
            existing: it.prepItems,
            dismissed: it.dismissedSuggestions,
            hasOvernightLeg:
                dep != null &&
                trip?.trip.startDay != null &&
                dep.isBefore(
                  DateTime(
                    trip!.trip.startDay!.year,
                    trip.trip.startDay!.month,
                    trip.trip.startDay!.day,
                  ),
                ),
          );

    final existingTitles = {
      for (final p in it.prepItems) p.title.toLowerCase(),
    };
    final quickPool =
        _activeListKey == _kPackKey || (customMatch?.isPackList ?? false)
        ? _kPackEssentials
        : _kBeforeEssentials;
    final quickAvailable = _activeListKey == _kMissingKey
        ? const <String>[]
        : quickPool
              .where((x) => !existingTitles.contains(x.toLowerCase()))
              .toList();

    return TravelPageShell(
      eyebrow: trip?.trip.name ?? 'Travel',
      title: 'Checklists',
      scrollable: true,
      trailing: [
        IconButton(
          tooltip: 'Share checklist',
          icon: Icon(AppIcons.iosShare, color: t.labelSecondary, size: 20),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: () => _shareChecklists(
            tripName: trip?.trip.name ?? 'Trip',
            it: it,
            skippedItems: skippedItems,
            activeItems: rawActiveList,
          ),
        ),
        IconButton(
          key: const ValueKey('checklist_add_list_btn'),
          tooltip: 'New checklist',
          icon: Icon(AppIcons.playlistAdd, color: t.action, size: 22),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: _createNewList,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s4),

          // Compact overall readiness strip across ALL checklists.
          TravelWhiteCard(
            tinted: true,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s12,
              vertical: AppSpace.s10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        totalAll == 0
                            ? 'Create lists or add items'
                            : '$doneAll/$totalAll done · $totalMissingCount missing',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    TravelTag(
                      label: packingOpen
                          ? 'Pack now'
                          : dep != null
                          ? 'Pack ${DateFormat('d MMM').format(dep.subtract(const Duration(days: 1)))}'
                          : '${it.customLists.length + 2} lists',
                      tone: packingOpen
                          ? TravelTagTone.warning
                          : TravelTagTone.accent,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TravelMiniProgress(
                  value: totalAll == 0 ? 0 : progress,
                  color: doneAll == totalAll && totalAll > 0
                      ? t.success
                      : t.action,
                  height: 5,
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpace.s10),

          // Multi-city scope bar when a trip spans 2+ cities.
          if (hasMultiCity) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  TravelQuickChip(
                    label: 'All trip',
                    selected: _cityScopeId == _kAllCityScope,
                    onTap: () => setState(() => _cityScopeId = _kAllCityScope),
                  ),
                  for (final ch in it.cityChapters) ...[
                    const SizedBox(width: 6),
                    TravelQuickChip(
                      label: ch.city,
                      icon: ch.isDone
                          ? AppIcons.lock
                          : ch.isActive
                          ? AppIcons.myLocation
                          : AppIcons.mapPin,
                      selected: _cityScopeId == ch.id,
                      onTap: () => setState(() => _cityScopeId = ch.id),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s8),
          ],

          // Read-only locked snapshot banner for completed city scope.
          if (isScopeLocked && scopedChapter != null) ...[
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
                      '${scopedChapter.city} saved & locked · read-only record',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('checklist_unlock_city_btn'),
                    onPressed: () => _unlockCity(scopedChapter),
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
            const SizedBox(height: AppSpace.s8),
          ],

          // Horizontal multi-checklist switcher (`Missing`, `Before`, `Pack`, custom...).
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                TravelQuickChip(
                  label: 'Missing ($totalMissingCount)',
                  icon: AppIcons.warningAmber,
                  selected: _activeListKey == _kMissingKey,
                  onTap: () => setState(() {
                    _activeListKey = _kMissingKey;
                    _filter = _ItemFilter.all;
                  }),
                ),
                const SizedBox(width: 6),
                TravelQuickChip(
                  label:
                      'Before (${(scopedChapter == null ? skippedItems.length : 0) + beforeItems.where((p) => !p.done).length})',
                  selected: _activeListKey == _kBeforeKey,
                  onTap: () => setState(() {
                    _activeListKey = _kBeforeKey;
                    _filter = _ItemFilter.all;
                  }),
                ),
                const SizedBox(width: 6),
                TravelQuickChip(
                  label: 'Pack (${packItems.where((p) => !p.done).length})',
                  selected: _activeListKey == _kPackKey,
                  onTap: () => setState(() {
                    _activeListKey = _kPackKey;
                    _filter = _ItemFilter.all;
                  }),
                ),
                for (final cl in it.customLists) ...[
                  const SizedBox(width: 6),
                  TravelQuickChip(
                    label:
                        '${cl.name} (${scopedPrep.where((p) => p.listId == cl.id && !p.done).length})',
                    selected: _activeListKey == cl.id,
                    onTap: () => setState(() {
                      _activeListKey = cl.id;
                      _filter = _ItemFilter.all;
                    }),
                  ),
                ],
                const SizedBox(width: 6),
                TravelQuickChip(label: '+ List', onTap: _createNewList),
              ],
            ),
          ),

          // Custom list rename / delete controls.
          if (customMatch != null && !isScopeLocked) ...[
            const SizedBox(height: AppSpace.s8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    customMatch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _renameCustomList(customMatch),
                  icon: Icon(AppIcons.edit, size: 15, color: t.action),
                  label: Text(
                    'Rename',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.action,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(44, 36),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _deleteCustomList(customMatch),
                  icon: Icon(AppIcons.deleteOutline, size: 15, color: t.danger),
                  label: Text(
                    'Delete',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(44, 36),
                  ),
                ),
              ],
            ),
          ],

          // Quick-add row (hidden on Missing roll-up or locked city scope).
          if (_activeListKey != _kMissingKey && !isScopeLocked) ...[
            const SizedBox(height: AppSpace.s10),
            Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _input,
                    textCapitalization: TextCapitalization.sentences,
                    hintText:
                        'Add to ${_listNameForKey(_activeListKey, it.customLists)}',
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: AppSpace.s8),
                IconButton.filled(
                  tooltip: 'Add item',
                  onPressed: _add,
                  icon: const Icon(AppIcons.add, size: 20),
                  style: IconButton.styleFrom(
                    backgroundColor: t.action,
                    foregroundColor: t.onAction,
                    minimumSize: const Size(44, 44),
                  ),
                ),
              ],
            ),
          ],

          // Care medicine pack nudge when scheduled doses fall during trip dates.
          if (showMedsNudge) ...[
            const SizedBox(height: AppSpace.s10),
            TravelWhiteCard(
              borderColor: t.success.withValues(alpha: 0.4),
              padding: const EdgeInsets.all(AppSpace.s12),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: t.success.withValues(alpha: 0.14),
                      borderRadius: AppGeometry.roundedr10,
                    ),
                    child: Icon(
                      AppIcons.medication,
                      size: 17,
                      color: t.success,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CARE MEDS · ${doses.$2} DOSES',
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: t.success,
                            fontSize: 10,
                            letterSpacing: 0.7,
                          ),
                        ),
                        Text(
                          'Pack medicines ($tripDays day${tripDays == 1 ? '' : 's'})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentButton.tonal(
                    label: 'Skip',
                    compact: true,
                    onPressed: () =>
                        notifier.dismissSuggestion('__care_meds__'),
                  ),
                  const SizedBox(width: 6),
                  AscentButton.primary(
                    label: 'Add',
                    compact: true,
                    onPressed: () async {
                      await notifier.addPrepItem(
                        TripPrepItem(
                          id: newUuid(),
                          title:
                              'Pack medicines ($tripDays day${tripDays == 1 ? '' : 's'})',
                          category: TripPrepCategory.carry,
                          timing: TripPrepTiming.nightBefore,
                          cityId: scopedChapter?.id,
                        ),
                      );
                      await notifier.dismissSuggestion('__care_meds__');
                      TravelChecklistAlerts.syncSoon(
                        ref.read(databaseProvider),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],

          // Progressive search & filter strip for large lists (6+ items).
          if (showSearch) ...[
            const SizedBox(height: AppSpace.s8),
            AppTextField(
              controller: _searchCtrl,
              hintText: 'Search items...',
              prefixIcon: const Icon(AppIcons.search, size: 18),
              onChanged: (v) => setState(() => _query = v),
            ),
          ],
          if (rawActiveList.length >= 4 && _activeListKey != _kMissingKey) ...[
            const SizedBox(height: AppSpace.s8),
            Row(
              children: [
                for (final (f, label) in [
                  (_ItemFilter.all, 'All (${rawActiveList.length})'),
                  (
                    _ItemFilter.open,
                    'Open (${rawActiveList.where((p) => !p.done).length})',
                  ),
                  (
                    _ItemFilter.done,
                    'Done (${rawActiveList.where((p) => p.done).length})',
                  ),
                ]) ...[
                  if (f != _ItemFilter.all) const SizedBox(width: 6),
                  TravelQuickChip(
                    label: label,
                    selected: _filter == f,
                    onTap: () => setState(() => _filter = f),
                  ),
                ],
              ],
            ),
          ],

          // Skipped setup items (on Missing and Before tabs, full-trip scope).
          if (scopedChapter == null &&
              (_activeListKey == _kMissingKey ||
                  _activeListKey == _kBeforeKey) &&
              skippedItems.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s12),
            const TravelSectionLabel(label: 'Pending bookings & setup'),
            const SizedBox(height: 6),
            TravelWhiteCard(
              padding: const EdgeInsets.symmetric(vertical: 2),
              borderColor: t.warning.withValues(alpha: 0.4),
              child: Column(
                children: [
                  for (final (i, item) in skippedItems.indexed) ...[
                    if (i > 0) Divider(height: 1, color: tr.line),
                    TravelCompactRow(
                      icon: item.isBooking ? AppIcons.ticket : AppIcons.shield,
                      title: item.title,
                      subtitle: 'Tap to complete',
                      trailingText: 'Fill',
                      trailingColor: t.action,
                      onTap: () => context.open(item.route),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // Compact open/missing items list (tight density built for 100+ items!).
          if (openItems.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s12),
            TravelSectionLabel(
              label: _activeListKey == _kMissingKey
                  ? 'Missing across all lists'
                  : 'Open items',
              trailing: Text(
                '${openItems.length}',
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 6),
            TravelWhiteCard(
              tinted: isScopeLocked,
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                children: [
                  for (final (i, item) in openItems.indexed) ...[
                    if (i > 0) Divider(height: 1, color: tr.line),
                    _CompactChecklistRow(
                      item: item,
                      listTag: _activeListKey == _kMissingKey
                          ? _itemListTag(item, it.customLists)
                          : null,
                      onToggle: isScopeLocked
                          ? null
                          : () {
                              AscentHaptics.lightImpact();
                              notifier.togglePrepDone(item.id);
                              TravelChecklistAlerts.syncSoon(
                                ref.read(databaseProvider),
                              );
                            },
                      onEdit: isScopeLocked
                          ? null
                          : () => _editItem(item, it.customLists),
                      onDelete: isScopeLocked
                          ? null
                          : () => _confirmDeleteItem(item),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // Collapsible completed items section so open items always lead.
          if (doneItems.isNotEmpty && _activeListKey != _kMissingKey) ...[
            const SizedBox(height: AppSpace.s12),
            InkWell(
              onTap: () {
                AscentHaptics.selectionClick();
                setState(() => _doneCollapsed = !_doneCollapsed);
              },
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Text(
                      'COMPLETED (${doneItems.length})',
                      style: AscentTextStyles.eyebrow.copyWith(
                        color: t.labelSecondary,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      _doneCollapsed
                          ? AppIcons.chevronRight
                          : AppIcons.expandMore,
                      size: 16,
                      color: t.labelTertiary,
                    ),
                  ],
                ),
              ),
            ),
            if (!_doneCollapsed)
              TravelWhiteCard(
                tinted: true,
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  children: [
                    for (final (i, item) in doneItems.indexed) ...[
                      if (i > 0) Divider(height: 1, color: tr.line),
                      _CompactChecklistRow(
                        item: item,
                        onToggle: isScopeLocked
                            ? null
                            : () {
                                AscentHaptics.lightImpact();
                                notifier.togglePrepDone(item.id);
                                TravelChecklistAlerts.syncSoon(
                                  ref.read(databaseProvider),
                                );
                              },
                        onEdit: isScopeLocked
                            ? null
                            : () => _editItem(item, it.customLists),
                        onDelete: isScopeLocked
                            ? null
                            : () => _confirmDeleteItem(item),
                      ),
                    ],
                  ],
                ),
              ),
          ],

          if (openItems.isEmpty &&
              doneItems.isEmpty &&
              !((_activeListKey == _kMissingKey ||
                      _activeListKey == _kBeforeKey) &&
                  skippedItems.isNotEmpty)) ...[
            const SizedBox(height: AppSpace.s12),
            TravelWhiteCard(
              tinted: true,
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Text(
                _activeListKey == _kMissingKey
                    ? 'Nothing missing — every checklist item is done!'
                    : q.isNotEmpty
                    ? 'No items match "$q".'
                    : 'No items yet. Add one above or tap a quick pick below.',
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  fontSize: 13.5,
                ),
              ),
            ),
          ],

          // Smart contextual suggestion.
          if (suggestion != null && !isScopeLocked) ...[
            const SizedBox(height: AppSpace.s12),
            TravelWhiteCard(
              borderColor: t.action.withValues(alpha: 0.3),
              padding: const EdgeInsets.all(AppSpace.s12),
              child: Row(
                children: [
                  Icon(AppIcons.sparkleFill, size: 17, color: t.action),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SUGGESTION',
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: t.action,
                            fontSize: 10,
                            letterSpacing: 0.8,
                          ),
                        ),
                        Text(
                          suggestion.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.label,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentButton.tonal(
                    label: 'Skip',
                    compact: true,
                    onPressed: () => notifier.dismissSuggestion(suggestion.key),
                  ),
                  const SizedBox(width: 6),
                  AscentButton.primary(
                    label: 'Add',
                    compact: true,
                    onPressed: () async {
                      await notifier.addPrepItem(
                        TripPrepItem(
                          id: newUuid(),
                          title: suggestion.title,
                          category: suggestion.category,
                          timing: suggestion.timing,
                          listId: customMatch?.id,
                          cityId: scopedChapter?.id,
                        ),
                      );
                      await notifier.dismissSuggestion(suggestion.key);
                      TravelChecklistAlerts.syncSoon(
                        ref.read(databaseProvider),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],

          if (quickAvailable.isNotEmpty && !isScopeLocked) ...[
            const SizedBox(height: AppSpace.s14),
            const TravelSectionLabel(label: 'Quick add'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in quickAvailable)
                  TravelQuickChip(label: '+ $item', onTap: () => _add(item)),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.s24),
        ],
      ),
    );
  }
}

/// Sleek, compact checklist row built to scale smoothly to 50–100+ items
/// without bloating typography or causing overflow.
class _CompactChecklistRow extends StatelessWidget {
  const _CompactChecklistRow({
    required this.item,
    this.listTag,
    this.onToggle,
    this.onEdit,
    this.onDelete,
  });

  final TripPrepItem item;
  final String? listTag;
  final VoidCallback? onToggle;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onToggle,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s10,
            vertical: 4,
          ),
          child: Row(
            children: [
              Icon(
                item.done
                    ? AppIcons.checkCircle
                    : AppIcons.radioButtonUnchecked,
                size: 19,
                color: item.done ? t.success : t.labelTertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        fontSize: 13.5,
                        color: item.done ? t.labelTertiary : t.label,
                        fontWeight: item.done
                            ? FontWeight.w400
                            : FontWeight.w500,
                        decoration: item.done
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    if (listTag != null)
                      Text(
                        listTag!,
                        maxLines: 1,
                        style: AscentTextStyles.meta.copyWith(
                          fontSize: 11,
                          color: t.action,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              if (onEdit != null)
                IconButton(
                  tooltip: 'Edit item',
                  icon: Icon(AppIcons.edit, size: 16, color: t.labelTertiary),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: const EdgeInsets.all(6),
                  onPressed: onEdit,
                ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Delete item',
                  icon: Icon(
                    AppIcons.deleteOutline,
                    size: 16,
                    color: t.labelTertiary,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: const EdgeInsets.all(6),
                  onPressed: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
