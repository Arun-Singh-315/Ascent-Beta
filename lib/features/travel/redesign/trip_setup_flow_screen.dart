import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/notifications/travel_checklist_alerts.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/doc_validation.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_slot_truth.dart';
import '../../../core/travel/travel_vault_bridge.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_scope_infer.dart';
import '../../../core/utils/uuid.dart';
import '../../../core/validation/input_validators.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/add_booking_screen.dart';
import 'travel_chrome.dart';

enum _SetupChapter { basics, bookings, prepDocs, review, done }

_SetupChapter _chapterFromParam(String? raw) => switch (raw) {
  'arrive' || 'stay' || 'depart' || 'bookings' => _SetupChapter.bookings,
  'local' || 'prep' || 'docs' => _SetupChapter.prepDocs,
  'summary' || 'review' => _SetupChapter.review,
  _ => _SetupChapter.basics,
};

const _kBudgetQuickPicks = [5000, 15000, 30000, 50000];
const _kTransitQuickPicks = [
  'Metro',
  'Ride-share',
  'Auto',
  'Rental car',
  'Self drive',
];
const _kBeforeQuickChips = [
  'Confirm stay check-in',
  'Carry physical ID',
  'Download offline maps',
  'Book airport ride',
];
const _kPackQuickChips = [
  'Phone charger',
  'Power bank',
  'Headphones',
  'Water bottle',
  'Toiletries',
  'Umbrella',
];

/// Consolidated, Apple-white 4-chapter interactive Trip Setup Studio (`/travel/new`):
/// Replaces 17 lonely 1-question wizard screens with 4 rich, zero-void chapters
/// paired with a **live updating boarding-pass preview**, instant transitions
/// (no fake splash timers), vertical route timeline, 1-tap smart shortcuts, and
/// complete deep-link support (`?city=&id=&step=`).
class TripSetupFlowScreen extends ConsumerStatefulWidget {
  const TripSetupFlowScreen({
    super.key,
    this.initialCity,
    this.initialPurpose,
    this.tripId,
    this.initialStep,
    this.returnToSummary = false,
  });

  final String? initialCity;
  final String? initialPurpose;
  final String? tripId;
  final String? initialStep;
  final bool returnToSummary;

  @override
  ConsumerState<TripSetupFlowScreen> createState() =>
      _TripSetupFlowScreenState();
}

class _TripSetupFlowScreenState extends ConsumerState<TripSetupFlowScreen> {
  final _cityCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _friendCtrl = TextEditingController();
  final _stayNameCtrl = TextEditingController();
  final _onwardCtrl = TextEditingController();
  final _localCtrl = TextEditingController();
  final _prepCtrl = TextEditingController();

  _SetupChapter _chapter = _SetupChapter.basics;
  bool _returningToReview = false;
  bool _seeded = false;
  bool _saving = false;

  String? _tripId;
  String _city = '';
  TripPurpose _purpose = TripPurpose.vacation;
  TripScope _scope = TripScope.domestic;
  DateTime? _startDay;
  DateTime? _endDay;
  double? _budget;
  bool _solo = true;
  final List<String> _friends = [];
  bool _departHome = true;
  bool _remindOnArrival = false;
  TripPrepTiming _prepTiming = TripPrepTiming.now;
  bool _carryIdReminder = true;
  BookingKind _arriveKind = BookingKind.train;
  BookingKind _departKind = BookingKind.flight;
  bool _editingStay = false;

  static const _draftKey = 'ascent_trip_setup_draft_v1';

  bool get _hasAnyDraftInput =>
      _cityCtrl.text.trim().isNotEmpty ||
      _reasonCtrl.text.trim().isNotEmpty ||
      _budgetCtrl.text.trim().isNotEmpty ||
      _onwardCtrl.text.trim().isNotEmpty ||
      _startDay != null ||
      _endDay != null;

  void _saveSetupDraft() {
    if (_tripId != null || !_hasAnyDraftInput) return;
    final payload = jsonEncode({
      'city': _cityCtrl.text.trim(),
      'reason': _reasonCtrl.text.trim(),
      'budget': _budgetCtrl.text.trim(),
      'onward': _onwardCtrl.text.trim(),
      'purpose': _purpose.name,
      if (_startDay != null) 'start': _startDay!.toIso8601String(),
      if (_endDay != null) 'end': _endDay!.toIso8601String(),
    });
    ref.read(sharedPreferencesProvider).setString(_draftKey, payload).ignore();
  }

  void _clearSetupDraft() {
    ref.read(sharedPreferencesProvider).remove(_draftKey).ignore();
  }

  void _restoreSetupDraftIfFresh() {
    if (_tripId != null || _cityCtrl.text.trim().isNotEmpty) return;
    final raw = ref.read(sharedPreferencesProvider).getString(_draftKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final city = (m['city'] as String?) ?? '';
      final reason = (m['reason'] as String?) ?? '';
      final budget = (m['budget'] as String?) ?? '';
      final onward = (m['onward'] as String?) ?? '';
      if (city.isNotEmpty) {
        _city = city;
        _cityCtrl.text = city;
        final inferred = inferScopeFromPlace(city);
        if (inferred != null) _scope = inferred;
      }
      if (reason.isNotEmpty) _reasonCtrl.text = reason;
      if (budget.isNotEmpty) _budgetCtrl.text = budget;
      if (onward.isNotEmpty) _onwardCtrl.text = onward;
      final pName = m['purpose'] as String?;
      if (pName != null) {
        final match = TripPurpose.values.where((p) => p.name == pName);
        if (match.isNotEmpty) _purpose = match.first;
      }
      final s = m['start'] as String?;
      final e = m['end'] as String?;
      if (s != null) _startDay = DateTime.tryParse(s);
      if (e != null) _endDay = DateTime.tryParse(e);
    } catch (_) {
      _clearSetupDraft();
    }
  }

  @override
  void initState() {
    super.initState();
    _tripId = widget.tripId;
    if (widget.initialPurpose != null && _tripId == null) {
      final match = TripPurpose.values.where(
        (p) => p.name == widget.initialPurpose,
      );
      if (match.isNotEmpty) _purpose = match.first;
    }
    final seedCity = (widget.initialCity ?? '').trim();
    if (seedCity.isNotEmpty && _tripId == null) {
      _city = seedCity;
      _cityCtrl.text = seedCity;
      final inferred = inferScopeFromPlace(seedCity);
      if (inferred != null) _scope = inferred;
    } else if (_tripId != null) {
      _chapter = _chapterFromParam(widget.initialStep);
      _returningToReview =
          widget.returnToSummary ||
          (widget.initialStep != null && widget.initialStep != 'summary');
    } else {
      _restoreSetupDraftIfFresh();
    }
    _cityCtrl.addListener(_onCityChanged);
    _budgetCtrl.addListener(_refreshPreview);
    _reasonCtrl.addListener(_refreshPreview);
    _onwardCtrl.addListener(_refreshPreview);
  }

  void _onCityChanged() {
    final text = _cityCtrl.text.trim();
    _city = text;
    final inferred = text.isEmpty ? null : inferScopeFromPlace(text);
    if (inferred != null && inferred != _scope) {
      _scope = inferred;
    }
    _saveSetupDraft();
    if (mounted) setState(() {});
  }

  void _refreshPreview() {
    _saveSetupDraft();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cityCtrl.removeListener(_onCityChanged);
    _budgetCtrl.removeListener(_refreshPreview);
    _reasonCtrl.removeListener(_refreshPreview);
    _onwardCtrl.removeListener(_refreshPreview);
    _cityCtrl.dispose();
    _reasonCtrl.dispose();
    _budgetCtrl.dispose();
    _friendCtrl.dispose();
    _stayNameCtrl.dispose();
    _onwardCtrl.dispose();
    _localCtrl.dispose();
    _prepCtrl.dispose();
    super.dispose();
  }

  void _seedExistingIfNeeded() {
    if (_seeded || _tripId == null) return;
    final trip = ref.watch(tripProvider(_tripId!)).value;
    if (trip == null) return;
    final it = ref.watch(tripItineraryProvider(_tripId!));
    _seeded = true;
    _city = it.stops.isNotEmpty ? it.stops.first : trip.trip.name;
    _cityCtrl.text = _city;
    _reasonCtrl.text = trip.trip.name;
    _purpose = it.purpose;
    _scope = it.scope;
    _startDay = trip.trip.startDay;
    _endDay = trip.trip.endDay;
    _budget = trip.trip.budget;
    if (_budget != null && _budget! > 0) {
      _budgetCtrl.text = _budget!.round().toString();
    }
    _friends
      ..clear()
      ..addAll([
        for (final p in trip.people)
          if (!p.isMe) p.name,
      ]);
    _solo = _friends.isEmpty;
    _departHome = it.onwardCity.trim().isEmpty;
    _onwardCtrl.text = it.onwardCity;
    _localCtrl.text = it.localPlanNote;
    _remindOnArrival = it.remindOnArrival;
    _carryIdReminder = it.carryPhysicalIdReminder;
  }

  void _go(_SetupChapter next, {bool bypassReturn = false}) {
    AscentHaptics.selectionClick();
    if (_returningToReview &&
        !bypassReturn &&
        _chapter != _SetupChapter.review) {
      setState(() {
        _returningToReview = false;
        _chapter = _SetupChapter.review;
      });
      return;
    }
    setState(() => _chapter = next);
  }

  Future<void> _goBack() async {
    if (_returningToReview && _chapter != _SetupChapter.review) {
      final leave = await AscentDialog.confirm(
        context: context,
        title: 'Return to review?',
        content:
            'Any unsaved tweaks on this step will be kept only after saving.',
        confirmLabel: 'Go back',
      );
      if (leave != true || !mounted) return;
      setState(() {
        _returningToReview = false;
        _chapter = _SetupChapter.review;
      });
      return;
    }
    final prev = switch (_chapter) {
      _SetupChapter.basics => null,
      _SetupChapter.bookings => _SetupChapter.basics,
      _SetupChapter.prepDocs => _SetupChapter.bookings,
      _SetupChapter.review => _SetupChapter.prepDocs,
      _SetupChapter.done => null,
    };
    if (prev == null) {
      if (_hasAnyDraftInput && _chapter == _SetupChapter.basics) {
        final leave = await AscentDialog.confirm(
          context: context,
          title: 'Leave trip setup?',
          content:
              'Your draft is kept safely on this phone so you can resume anytime.',
          confirmLabel: 'Keep draft & leave',
          cancelLabel: 'Stay',
        );
        if (leave != true || !mounted) return;
        _saveSetupDraft();
      }
      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).maybePop();
      } else {
        context.go('/travel');
      }
      return;
    }
    setState(() => _chapter = prev);
  }

  Future<String> _ensureTripSaved() async {
    final travel = ref.read(travelServiceProvider);
    final name = defaultTripTitle(
      city: _city.isEmpty ? 'Trip' : _city,
      purpose: _purpose,
      customReason: _reasonCtrl.text,
    );
    final parsedBudget = double.tryParse(
      _budgetCtrl.text.replaceAll(',', '').trim(),
    );
    _budget = parsedBudget != null && parsedBudget > 0 ? parsedBudget : null;

    String id;
    if (_tripId != null) {
      id = _tripId!;
      await travel.editTrip(
        id,
        name: name,
        start: Value(_startDay),
        end: Value(_endDay),
        budget: Value(_budget),
      );
      final existingPeople =
          (ref.read(tripProvider(id)).value?.people ?? const [])
              .map((p) => p.name.toLowerCase())
              .toSet();
      for (final f in _friends) {
        if (!existingPeople.contains(f.toLowerCase())) {
          await travel.addPerson(id, f);
        }
      }
    } else {
      id = await travel.createTrip(
        name: name,
        start: _startDay,
        end: _endDay,
        budget: _budget,
        people: _solo ? const [] : _friends,
      );
      _tripId = id;
      _clearSetupDraft();
    }

    final itStore = ref.read(tripItineraryStoreProvider);
    final current = itStore.read(id);
    final mainCity = _city.trim();
    final onward = _departHome ? '' : _onwardCtrl.text.trim();
    final stops = mainCity.isEmpty ? current.stops : [mainCity];
    final isOneDay = isSameCalendarDayTrip(_startDay, _endDay);
    // Auto-seed clean City Chapters when none exist yet, and keep the first
    // city's needsStay aligned when dates switch to/from a 1-day trip.
    var chapters = current.cityChapters;
    if (chapters.isEmpty && mainCity.isNotEmpty) {
      chapters = [
        TripCityChapter(
          id: newUuid(),
          city: mainCity,
          startDay: _startDay,
          endDay: _endDay,
          needsStay: !isOneDay,
          status: TripCityStatus.active,
        ),
        if (onward.isNotEmpty)
          TripCityChapter(
            id: newUuid(),
            city: onward,
            needsStay: true,
            status: TripCityStatus.upcoming,
          ),
      ];
    } else if (chapters.isNotEmpty && !chapters.first.isReadOnly) {
      final hasStay = (ref.read(tripBookingsProvider(id)).value ?? const [])
          .any((b) => !b.cancelled && b.kind == BookingKind.stay);
      if (!hasStay && chapters.first.needsStay != !isOneDay) {
        chapters = [
          chapters.first.copyWith(
            startDay: () => _startDay,
            endDay: () => _endDay,
            needsStay: !isOneDay,
          ),
          ...chapters.skip(1),
        ];
      }
    }
    await itStore.save(
      current.copyWith(
        purpose: _purpose,
        scope: _scope,
        stops: stops,
        roundTrip: _departHome,
        onwardCity: onward,
        localPlanNote: _localCtrl.text.trim(),
        remindOnArrival: _remindOnArrival,
        carryPhysicalIdReminder: _carryIdReminder,
        cityChapters: chapters,
        isDraft:
            _chapter != _SetupChapter.review && current.isDraft ||
            widget.tripId == null && _chapter != _SetupChapter.review,
      ),
    );
    ref.invalidate(tripItineraryProvider(id));
    ref.invalidate(tripProvider(id));
    return id;
  }

  Future<void> _setSkipped(String key, bool skipped) async {
    final id = _tripId;
    if (id == null) return;
    await ref
        .read(tripItineraryProvider(id).notifier)
        .setStepSkipped(key, skipped: skipped);
  }

  Future<void> _openScanner(BookingKind kind, String slotKey) async {
    final id = await _ensureTripSaved();
    if (!mounted) return;
    final beforeCount = (ref.read(tripBookingsProvider(id)).value ?? const [])
        .where((b) => !b.cancelled)
        .length;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AddBookingScreen(tripId: id, kind: kind),
      ),
    );
    if (!mounted) return;
    ref.invalidate(tripBookingsProvider(id));
    final after = await ref.read(bookingServiceProvider).bookings(tripId: id);
    if (!mounted) return;
    final afterCount = after.where((b) => !b.cancelled).length;
    if (afterCount > beforeCount) {
      await _setSkipped(slotKey, false);
      if (slotKey == 'stay') _editingStay = false;
      AscentHaptics.lightImpact();
      if (mounted) {
        AscentSnackBar.show(context, message: 'Booking saved offline.');
        setState(() {});
      }
    }
  }

  Future<void> _saveStayByName() async {
    final stayName = _stayNameCtrl.text.trim();
    if (stayName.isEmpty) return;
    final id = await _ensureTripSaved();
    final start = _startDay ?? DateTime.now();
    await ref
        .read(bookingServiceProvider)
        .save(
          TicketDraft(
            kind: BookingKind.stay,
            title: stayName,
            start: start,
            end: _endDay,
          ),
          tripId: id,
        );
    await _setSkipped('stay', false);
    ref.invalidate(tripBookingsProvider(id));
    if (!mounted) return;
    _stayNameCtrl.clear();
    _editingStay = false;
    AscentHaptics.lightImpact();
    AscentSnackBar.show(context, message: 'Stay added.');
    setState(() {});
  }

  Future<void> _toggleStayWithFamily() async {
    final id = await _ensureTripSaved();
    await ref.read(tripItineraryProvider(id).notifier).toggleStaySkip('own');
    final nowOwn = ref
        .read(tripItineraryProvider(id))
        .skippedStays
        .contains('own');
    await _setSkipped('stay', nowOwn);
    if (!mounted) return;
    AscentHaptics.selectionClick();
    setState(() => _editingStay = false);
  }

  Future<void> _addPrepItem([String? preset]) async {
    final title = (preset ?? _prepCtrl.text).trim();
    if (title.isEmpty) return;
    final id = await _ensureTripSaved();
    await ref
        .read(tripItineraryProvider(id).notifier)
        .addPrepItem(
          TripPrepItem(
            id: newUuid(),
            title: title,
            category: _prepTiming == TripPrepTiming.nightBefore
                ? TripPrepCategory.carry
                : TripPrepCategory.buy,
            timing: _prepTiming,
          ),
        );
    if (preset == null) _prepCtrl.clear();
    AscentHaptics.lightImpact();
    if (mounted) setState(() {});
  }

  Future<void> _finishTrip() async {
    if (_saving) return;
    final tripLabel = defaultTripTitle(
      city: _city.isEmpty ? 'Trip' : _city,
      purpose: _purpose,
      customReason: _reasonCtrl.text,
    );
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Save "$tripLabel"?',
      content:
          '$_dateSummary · ${_scope == TripScope.international ? 'International' : 'Domestic'} · ${_solo ? 'Solo' : '${_friends.length + 1} going'}. Double-check everything looks right.',
      confirmLabel: 'Confirm & save',
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final id = await _ensureTripSaved();
      await ref.read(tripItineraryProvider(id).notifier).markFinalized();
      TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
      if (!mounted) return;
      AscentHaptics.mediumImpact();
      setState(() => _chapter = _SetupChapter.done);
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not save trip.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _applyQuickDate(String mode) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    AscentHaptics.selectionClick();
    setState(() {
      switch (mode) {
        case 'weekend':
          final daysUntilSat = (DateTime.saturday - today.weekday) % 7;
          final sat = today.add(
            Duration(days: daysUntilSat == 0 ? 7 : daysUntilSat),
          );
          _startDay = sat;
          _endDay = sat.add(const Duration(days: 1));
        case '3days':
          _startDay = today.add(const Duration(days: 7));
          _endDay = _startDay!.add(const Duration(days: 2));
        case 'week':
          _startDay = today.add(const Duration(days: 14));
          _endDay = _startDay!.add(const Duration(days: 6));
        case 'flexible':
          _startDay = null;
          _endDay = null;
      }
    });
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      initialDateRange: _startDay != null
          ? DateTimeRange(start: _startDay!, end: _endDay ?? _startDay!)
          : DateTimeRange(
              start: now.add(const Duration(days: 1)),
              end: now.add(const Duration(days: 2)),
            ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startDay = picked.start;
      _endDay = picked.end;
    });
  }

  String get _dateSummary {
    final fmt = DateFormat('d MMM');
    if (_startDay == null) return 'Flexible dates';
    if (_endDay == null || _endDay == _startDay) return fmt.format(_startDay!);
    final days = _endDay!.difference(_startDay!).inDays + 1;
    return '${fmt.format(_startDay!)}–${fmt.format(_endDay!)} ($days d)';
  }

  @override
  Widget build(BuildContext context) {
    _seedExistingIfNeeded();
    final t = context.tokens;

    if (_chapter == _SetupChapter.done) {
      return _DoneCelebration(
        tripName: defaultTripTitle(
          city: _city.isEmpty ? 'Trip' : _city,
          purpose: _purpose,
          customReason: _reasonCtrl.text,
        ),
        city: _city.isEmpty ? 'Destination' : _city,
        dateSummary: _dateSummary,
        scope: _scope,
        purpose: _purpose,
        startDay: _startDay,
        onOpenTrip: () => context.go('/travel/trip?id=${_tripId ?? ''}'),
        onHome: () => context.go('/home'),
      );
    }

    final chapterIdx = switch (_chapter) {
      _SetupChapter.basics => 0,
      _SetupChapter.bookings => 1,
      _SetupChapter.prepDocs => 2,
      _SetupChapter.review => 3,
      _SetupChapter.done => 3,
    };

    final body = switch (_chapter) {
      _SetupChapter.basics => _buildBasicsChapter(t),
      _SetupChapter.bookings => _buildBookingsChapter(t),
      _SetupChapter.prepDocs => _buildPrepDocsChapter(t),
      _SetupChapter.review => _buildReviewChapter(t),
      _SetupChapter.done => const SizedBox.shrink(),
    };

    return PopScope(
      canPop: _chapter == _SetupChapter.basics && !_returningToReview,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: TravelPageShell(
        eyebrow: 'Plan Trip',
        title: switch (_chapter) {
          _SetupChapter.basics => 'Trip basics',
          _SetupChapter.bookings => 'Journey & bookings',
          _SetupChapter.prepDocs => 'Prep, rides & docs',
          _SetupChapter.review => 'Review & launch',
          _SetupChapter.done => '',
        },
        onBack: _goBack,
        scrollable: true,
        trailing: [
          if (_chapter == _SetupChapter.bookings ||
              _chapter == _SetupChapter.prepDocs)
            TextButton(
              onPressed: () async {
                if (_chapter == _SetupChapter.bookings) {
                  await _ensureTripSaved();
                  if (mounted) _go(_SetupChapter.prepDocs);
                } else {
                  await _ensureTripSaved();
                  if (mounted) _go(_SetupChapter.review);
                }
              },
              child: Text(
                'Skip',
                style: AscentTextStyles.label.copyWith(color: t.labelSecondary),
              ),
            ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpace.s6),
            if (!_returningToReview) ...[
              TravelStepTrack(
                total: 4,
                current: chapterIdx,
                labels: const ['Basics', 'Bookings', 'Prep', 'Review'],
              ),
              const SizedBox(height: AppSpace.s14),
            ],
            // Persistent live boarding-pass preview updates as you configure!
            if (_chapter != _SetupChapter.review) ...[
              _LiveMiniPass(
                title: _reasonCtrl.text.trim().isNotEmpty
                    ? _reasonCtrl.text.trim()
                    : (_city.isEmpty ? 'Your new trip' : '$_city trip'),
                city: _city,
                onwardCity: _departHome ? '' : _onwardCtrl.text.trim(),
                purpose: _purpose,
                scope: _scope,
                dateSummary: _dateSummary,
                crewLabel: _solo ? 'Solo' : '${_friends.length + 1} going',
                budgetText: _budgetCtrl.text.trim().isEmpty
                    ? null
                    : '₹${_budgetCtrl.text.trim()}',
              ),
              const SizedBox(height: AppSpace.s16),
            ],
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(key: ValueKey(_chapter), child: body),
            ),
            const SizedBox(height: AppSpace.s20),
          ],
        ),
        footer: _buildFooter(),
      ),
    );
  }

  Widget _buildFooter() {
    if (_returningToReview && _chapter != _SetupChapter.review) {
      return AscentButton.primary(
        label: 'Save & back to review',
        onPressed: () async {
          await _ensureTripSaved();
          if (mounted) _go(_SetupChapter.review);
        },
      );
    }
    return switch (_chapter) {
      _SetupChapter.basics => AscentButton.primary(
        label: 'Next: Bookings',
        onPressed: () async {
          final cityErr = validatePlaceName(
            _cityCtrl.text,
            field: 'Destination',
          );
          if (cityErr != null) {
            AscentSnackBar.error(context, message: cityErr);
            return;
          }
          final dateErr = validateDateRange(_startDay, _endDay);
          if (dateErr != null) {
            AscentSnackBar.error(context, message: dateErr);
            return;
          }
          final budgetErr = validateAmount(
            _budgetCtrl.text,
            field: 'Budget',
            min: 1,
            max: 100000000,
            required: false,
          );
          if (budgetErr != null) {
            AscentSnackBar.error(context, message: budgetErr);
            return;
          }
          if (!_departHome && _onwardCtrl.text.trim().isNotEmpty) {
            final onwardErr = validatePlaceName(
              _onwardCtrl.text,
              field: 'Onward city',
            );
            if (onwardErr != null) {
              AscentSnackBar.error(context, message: onwardErr);
              return;
            }
          }
          final pendingFriend = _friendCtrl.text.trim();
          if (pendingFriend.isNotEmpty) {
            final fErr =
                validateHumanName(pendingFriend, field: 'Crew name') ??
                validateUniqueName(pendingFriend, _friends, field: 'Crew name');
            if (fErr != null) {
              AscentSnackBar.error(context, message: fErr);
              return;
            }
            _friends.add(pendingFriend);
            _friendCtrl.clear();
            _solo = false;
          }
          await _ensureTripSaved();
          if (mounted) _go(_SetupChapter.bookings);
        },
      ),
      _SetupChapter.bookings => AscentButton.primary(
        label: 'Next: Prep & docs',
        onPressed: () async {
          if (_stayNameCtrl.text.trim().isNotEmpty) await _saveStayByName();
          await _ensureTripSaved();
          if (mounted) _go(_SetupChapter.prepDocs);
        },
      ),
      _SetupChapter.prepDocs => AscentButton.primary(
        label: 'Review trip pass',
        onPressed: () async {
          if (_prepCtrl.text.trim().isNotEmpty) await _addPrepItem();
          await _ensureTripSaved();
          if (mounted) _go(_SetupChapter.review);
        },
      ),
      _SetupChapter.review => AscentButton.primary(
        label: _saving ? 'Saving…' : 'Save trip',
        onPressed: _saving ? null : _finishTrip,
      ),
      _SetupChapter.done => const SizedBox.shrink(),
    };
  }

  // ── CHAPTER 1: BASICS (Destination + Purpose + Dates + Crew + Budget) ──────
  Widget _buildBasicsChapter(AscentTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TravelSectionLabel(label: 'Destination & region'),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.all(AppSpace.s14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: _cityCtrl,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                prefixIcon: Icon(AppIcons.mapPin, color: t.action),
                hintText: 'e.g. Goa, Tokyo, Jaipur, London',
              ),
              const SizedBox(height: AppSpace.s10),
              AscentSegmentedControl<TripScope>(
                selected: _scope,
                onChanged: (v) {
                  AscentHaptics.selectionClick();
                  setState(() => _scope = v);
                },
                segments: const [
                  AscentSegment(value: TripScope.domestic, label: 'Domestic'),
                  AscentSegment(
                    value: TripScope.international,
                    label: 'International',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s14),

        const TravelSectionLabel(label: 'Trip title & purpose'),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.all(AppSpace.s14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: _reasonCtrl,
                textCapitalization: TextCapitalization.sentences,
                hintText: 'e.g. Weekend getaway, Work summit',
                onChanged: (v) {
                  final guessed = inferPurposeFromText(v);
                  if (guessed != null && guessed != _purpose) {
                    setState(() => _purpose = guessed);
                  }
                },
              ),
              const SizedBox(height: AppSpace.s10),
              Wrap(
                spacing: AppSpace.s6,
                runSpacing: AppSpace.s6,
                children: [
                  for (final p in TripPurpose.values)
                    TravelQuickChip(
                      label: p.label,
                      icon: tripPurposeIcon(p),
                      selected: _purpose == p,
                      onTap: () => setState(() => _purpose = p),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s14),

        const TravelSectionLabel(label: 'Dates'),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.all(AppSpace.s14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: _pickCustomDateRange,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: t.actionTint,
                          borderRadius: AppGeometry.roundedr10,
                        ),
                        child: Icon(
                          AppIcons.calendarToday,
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
                              _dateSummary,
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                            Text(
                              'Tap to pick exact dates',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_startDay != null)
                        IconButton(
                          tooltip: 'Clear dates',
                          icon: Icon(
                            AppIcons.close,
                            size: 18,
                            color: t.labelSecondary,
                          ),
                          onPressed: () => setState(() {
                            _startDay = null;
                            _endDay = null;
                          }),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.s10),
              Wrap(
                spacing: AppSpace.s6,
                runSpacing: AppSpace.s6,
                children: [
                  TravelQuickChip(
                    label: 'Weekend',
                    onTap: () => _applyQuickDate('weekend'),
                  ),
                  TravelQuickChip(
                    label: '3 days',
                    onTap: () => _applyQuickDate('3days'),
                  ),
                  TravelQuickChip(
                    label: '1 week',
                    onTap: () => _applyQuickDate('week'),
                  ),
                  TravelQuickChip(
                    label: 'Flexible',
                    selected: _startDay == null,
                    onTap: () => _applyQuickDate('flexible'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s14),

        const TravelSectionLabel(label: 'Travellers & budget'),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.all(AppSpace.s14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AscentSegmentedControl<bool>(
                selected: _solo,
                onChanged: (v) {
                  AscentHaptics.selectionClick();
                  setState(() => _solo = v);
                },
                segments: const [
                  AscentSegment(value: true, label: 'Just me'),
                  AscentSegment(value: false, label: 'With others'),
                ],
              ),
              if (!_solo) ...[
                const SizedBox(height: AppSpace.s10),
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _friendCtrl,
                        textCapitalization: TextCapitalization.words,
                        hintText: 'Add companion name',
                        onSubmitted: (_) {
                          final n = _friendCtrl.text.trim();
                          if (n.isEmpty) return;
                          setState(() {
                            _friends.add(n);
                            _friendCtrl.clear();
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    IconButton.filled(
                      tooltip: 'Add person',
                      onPressed: () {
                        final n = _friendCtrl.text.trim();
                        if (n.isEmpty) return;
                        setState(() {
                          _friends.add(n);
                          _friendCtrl.clear();
                        });
                      },
                      icon: const Icon(AppIcons.add),
                      style: IconButton.styleFrom(
                        backgroundColor: t.action,
                        foregroundColor: t.onAction,
                        minimumSize: const Size(44, 44),
                      ),
                    ),
                  ],
                ),
                if (_friends.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.s8),
                  Wrap(
                    spacing: AppSpace.s6,
                    runSpacing: AppSpace.s6,
                    children: [
                      for (final f in _friends)
                        Chip(
                          label: Text(f),
                          onDeleted: () => setState(() => _friends.remove(f)),
                        ),
                    ],
                  ),
                ],
              ],
              const SizedBox(height: AppSpace.s14),
              AppTextField(
                controller: _budgetCtrl,
                keyboardType: TextInputType.number,
                labelText: 'Optional budget (₹)',
                hintText: 'e.g. 15000',
              ),
              const SizedBox(height: AppSpace.s8),
              Wrap(
                spacing: AppSpace.s6,
                runSpacing: AppSpace.s6,
                children: [
                  for (final amt in _kBudgetQuickPicks)
                    TravelQuickChip(
                      label: '₹${amt ~/ 1000}k',
                      selected: _budgetCtrl.text.trim() == '$amt',
                      onTap: () => setState(() => _budgetCtrl.text = '$amt'),
                    ),
                  if (_budgetCtrl.text.trim().isNotEmpty)
                    TravelQuickChip(
                      label: 'No limit',
                      onTap: () => setState(() => _budgetCtrl.clear()),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── CHAPTER 2: VERTICAL ROUTE TIMELINE (Arrive · Stay · Depart) ───────────
  Widget _buildBookingsChapter(AscentTokens t) {
    final id = _tripId;
    final it = id == null
        ? TripItinerary(tripId: '')
        : ref.watch(tripItineraryProvider(id));
    final bookings = id == null
        ? const <BookingView>[]
        : ref.watch(tripBookingsProvider(id)).value ?? const [];
    final split = splitTripBookings(bookings);
    final isOneDay = isSameCalendarDayTrip(_startDay, _endDay);
    final stayWithFamily =
        it.skippedStays.contains('own') || it.skippedSteps.contains('stay');
    final stayDone = isStaySorted(
      it: it,
      stays: split.stays,
      isOneDay: isOneDay,
    );
    final doneCount =
        (split.arrive != null ? 1 : 0) +
        (stayDone ? 1 : 0) +
        (split.depart != null ? 1 : 0);
    final dest = _city.isEmpty ? 'destination' : _city;

    Widget modeChips(BookingKind selected, ValueChanged<BookingKind> onPick) =>
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.s8),
          child: Wrap(
            spacing: AppSpace.s6,
            runSpacing: AppSpace.s6,
            children: [
              for (final (kind, label, icon) in const [
                (BookingKind.train, 'Train', AppIcons.train),
                (BookingKind.flight, 'Flight', AppIcons.flight),
                (BookingKind.bus, 'Bus', AppIcons.bus),
              ])
                TravelQuickChip(
                  label: label,
                  icon: icon,
                  selected: selected == kind,
                  onTap: () => onPick(kind),
                ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TravelSectionLabel(
          label: 'Route bookings',
          trailing: TravelTag(
            label: '$doneCount/3 sorted',
            tone: doneCount == 3 ? TravelTagTone.success : TravelTagTone.accent,
          ),
        ),
        const SizedBox(height: AppSpace.s10),

        // 1. Arrive
        _TimelineBookingSlot(
          step: '1',
          eyebrow: 'ARRIVE',
          title: split.arrive?.row.title ?? 'Getting to $dest',
          subtitle: split.arrive != null
              ? DateFormat('d MMM · h:mm a').format(split.arrive!.row.startAt)
              : 'Train, flight, or bus PDF — read offline',
          icon: AppIcons.train,
          done: split.arrive != null,
          isLast: false,
          child: split.arrive != null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    modeChips(
                      _arriveKind,
                      (k) => setState(() => _arriveKind = k),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: AscentButton.primary(
                            label: 'Add ${_arriveKind.label}',
                            onPressed: () =>
                                _openScanner(_arriveKind, 'arrive'),
                          ),
                        ),
                        const SizedBox(width: AppSpace.s8),
                        AscentButton.tonal(
                          label: 'Later',
                          onPressed: () async {
                            await _ensureTripSaved();
                            await _setSkipped('arrive', true);
                            if (mounted) {
                              AscentSnackBar.show(
                                context,
                                message: 'Added Arrival ticket to Checklist.',
                              );
                              setState(() {});
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
        ),

        // 2. Stay (collapses cleanly once sorted — never keeps re-asking!)
        _TimelineBookingSlot(
          step: '2',
          eyebrow: 'STAY',
          title: split.stays.isNotEmpty
              ? split.stays.first.row.title
              : stayDone
              ? stayNotNeededTitle(it: it, isOneDay: isOneDay)
              : 'Where are you staying in $dest?',
          subtitle: split.stays.isNotEmpty
              ? (split.stays.length > 1
                    ? '${split.stays.length} stays saved'
                    : 'Stay saved')
              : stayDone
              ? 'No hotel voucher needed'
              : 'Upload voucher, type name, or mark with host',
          icon: AppIcons.hotel,
          done: stayDone,
          isLast: false,
          child: stayDone && !_editingStay
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('setup_stay_change_btn'),
                    onPressed: () => setState(() => _editingStay = true),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      split.stays.isNotEmpty
                          ? 'Add / change stay'
                          : 'Change stay choice',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _stayNameCtrl,
                            textCapitalization: TextCapitalization.words,
                            hintText: 'Hotel or venue name',
                            onSubmitted: (_) => _saveStayByName(),
                          ),
                        ),
                        const SizedBox(width: AppSpace.s8),
                        IconButton.filled(
                          tooltip: 'Save stay name',
                          onPressed: _saveStayByName,
                          icon: const Icon(AppIcons.check),
                          style: IconButton.styleFrom(
                            backgroundColor: t.action,
                            foregroundColor: t.onAction,
                            minimumSize: const Size(44, 44),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.s8),
                    Wrap(
                      spacing: AppSpace.s6,
                      runSpacing: AppSpace.s6,
                      children: [
                        TravelQuickChip(
                          label: 'Upload voucher',
                          icon: AppIcons.filePdf,
                          onTap: () => _openScanner(BookingKind.stay, 'stay'),
                        ),
                        TravelQuickChip(
                          label: 'Family / host',
                          icon: AppIcons.home,
                          selected: stayWithFamily,
                          onTap: _toggleStayWithFamily,
                        ),
                      ],
                    ),
                  ],
                ),
        ),

        // 3. Depart / Onward
        _TimelineBookingSlot(
          step: '3',
          eyebrow: _departHome ? 'DEPART' : 'ONWARD',
          title:
              split.depart?.row.title ??
              (_departHome
                  ? 'Returning from $dest'
                  : 'Onward to ${_onwardCtrl.text.trim().isEmpty ? 'next city' : _onwardCtrl.text.trim()}'),
          subtitle: split.depart != null
              ? DateFormat('d MMM · h:mm a').format(split.depart!.row.startAt)
              : 'Head home or continue to another city',
          icon: AppIcons.flight,
          done: split.depart != null,
          isLast: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AscentSegmentedControl<bool>(
                selected: _departHome,
                onChanged: (v) {
                  AscentHaptics.selectionClick();
                  setState(() => _departHome = v);
                },
                segments: const [
                  AscentSegment(value: true, label: 'Back home'),
                  AscentSegment(value: false, label: 'Another city'),
                ],
              ),
              if (!_departHome) ...[
                const SizedBox(height: AppSpace.s8),
                AppTextField(
                  controller: _onwardCtrl,
                  textCapitalization: TextCapitalization.words,
                  hintText: 'Next city (e.g. Bengaluru)',
                ),
              ],
              if (split.depart == null) ...[
                const SizedBox(height: AppSpace.s8),
                modeChips(_departKind, (k) => setState(() => _departKind = k)),
                Row(
                  children: [
                    Expanded(
                      child: AscentButton.primary(
                        label: 'Add ${_departKind.label}',
                        onPressed: () => _openScanner(_departKind, 'depart'),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    AscentButton.tonal(
                      label: 'Later',
                      onPressed: () async {
                        await _ensureTripSaved();
                        await _setSkipped('depart', true);
                        if (mounted) {
                          AscentSnackBar.show(
                            context,
                            message: 'Added Departure ticket to Checklist.',
                          );
                          setState(() {});
                        }
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── CHAPTER 3: RIDES, PREP & SECURED DOCS ─────────────────────────────────
  Widget _buildPrepDocsChapter(AscentTokens t) {
    final id = _tripId;
    final it = id == null
        ? TripItinerary(tripId: '')
        : ref.watch(tripItineraryProvider(id));
    final bookings = id == null
        ? const <BookingView>[]
        : ref.watch(tripBookingsProvider(id)).value ?? const [];
    final slots = structuredDocsForTrip(
      scope: _scope,
      purpose: _purpose,
    ).take(3).toList();
    final chips = _prepTiming == TripPrepTiming.nightBefore
        ? _kPackQuickChips
        : _kBeforeQuickChips;
    final existingTitles = {
      for (final p in it.prepItems) p.title.toLowerCase(),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Local arrival rides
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
              ),
              const SizedBox(height: AppSpace.s8),
              Wrap(
                spacing: AppSpace.s6,
                runSpacing: AppSpace.s6,
                children: [
                  for (final mode in _kTransitQuickPicks)
                    TravelQuickChip(
                      label: mode,
                      selected: _localCtrl.text.toLowerCase().contains(
                        mode.toLowerCase(),
                      ),
                      onTap: () {
                        final cur = _localCtrl.text.trim();
                        setState(() {
                          _localCtrl.text = cur.isEmpty ? mode : '$cur, $mode';
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.s6),
              TravelSwitchRow(
                title: 'Arrival-day ride check-in',
                subtitle: 'Gentle nudge to log local cab or metro fares.',
                value: _remindOnArrival,
                onChanged: (v) => setState(() => _remindOnArrival = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s14),

        // Checklist & packing
        TravelSectionLabel(
          label: 'Checklist & packing',
          trailing: Text(
            '${it.prepItems.length} added',
            style: AscentTextStyles.meta.copyWith(
              color: t.action,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.all(AppSpace.s14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AscentSegmentedControl<TripPrepTiming>(
                selected: _prepTiming,
                onChanged: (v) => setState(() => _prepTiming = v),
                segments: const [
                  AscentSegment(
                    value: TripPrepTiming.now,
                    label: 'Before trip',
                  ),
                  AscentSegment(
                    value: TripPrepTiming.nightBefore,
                    label: 'Pack day before',
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s10),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _prepCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      hintText: _prepTiming == TripPrepTiming.nightBefore
                          ? 'e.g. Charger, sunglasses, shoes'
                          : 'e.g. Renew pass, confirm check-in',
                      onSubmitted: (_) => _addPrepItem(),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                  IconButton.filled(
                    onPressed: _addPrepItem,
                    icon: const Icon(AppIcons.add),
                    style: IconButton.styleFrom(
                      backgroundColor: t.action,
                      foregroundColor: t.onAction,
                      minimumSize: const Size(44, 44),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s10),
              Wrap(
                spacing: AppSpace.s6,
                runSpacing: AppSpace.s6,
                children: [
                  for (final chip in chips)
                    if (!existingTitles.contains(chip.toLowerCase()))
                      TravelQuickChip(
                        label: '+ $chip',
                        onTap: () => _addPrepItem(chip),
                      ),
                ],
              ),
              if (it.prepItems.isNotEmpty) ...[
                const SizedBox(height: AppSpace.s10),
                Divider(height: 1, color: context.travel.line),
                const SizedBox(height: AppSpace.s8),
                Wrap(
                  spacing: AppSpace.s6,
                  runSpacing: AppSpace.s6,
                  children: [
                    for (final item in it.prepItems.take(6))
                      TravelTag(
                        label: item.title,
                        tone: isPackTimingItem(item)
                            ? TravelTagTone.neutral
                            : TravelTagTone.accent,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s14),

        // Secured documents
        const TravelSectionLabel(label: 'Documents · auto-locked'),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
          child: Column(
            children: [
              for (final (i, slot) in slots.indexed) ...[
                if (i > 0) Divider(height: 1, color: context.travel.line),
                Builder(
                  builder: (_) {
                    final ready =
                        ((matchDocBooking(
                              slot.key,
                              bookings,
                            )?.files.isNotEmpty) ??
                            false) ||
                        it.vaultDocLinks.containsKey(slot.key) ||
                        it.checkedDocs.contains(slot.key);
                    final isGov = isGovernmentIdSlot(slot.key);
                    return TravelCompactRow(
                      icon: isGov ? AppIcons.lock : AppIcons.description,
                      title: slot.title,
                      subtitle: ready
                          ? 'Saved securely offline'
                          : isGov
                          ? 'Biometric / Vault PIN protected'
                          : 'Optional offline copy',
                      trailingText: ready ? 'Ready' : 'Add',
                      trailingColor: ready ? t.success : t.action,
                      onTap: () async {
                        final tripId = await _ensureTripSaved();
                        if (!mounted) return;
                        if (isGov) {
                          final ok = await ensureVaultAccess(context, ref);
                          if (!ok || !mounted) return;
                        }
                        context.open('/travel/docs?id=$tripId');
                      },
                    );
                  },
                ),
              ],
              Divider(height: 1, color: context.travel.line),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s14,
                  vertical: AppSpace.s4,
                ),
                child: TravelSwitchRow(
                  title: 'Remind to carry physical ID',
                  subtitle: 'Included in day-before departure reminder.',
                  value: _carryIdReminder,
                  onChanged: (v) => setState(() => _carryIdReminder = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── CHAPTER 4: REVIEW BOARDING PASS ───────────────────────────────────────
  Widget _buildReviewChapter(AscentTokens t) {
    final id = _tripId;
    final it = id == null
        ? TripItinerary(tripId: '')
        : ref.watch(tripItineraryProvider(id));
    final bookings = id == null
        ? const <BookingView>[]
        : ref.watch(tripBookingsProvider(id)).value ?? const [];
    final split = splitTripBookings(bookings);
    final stayDone = isStaySorted(
      it: it,
      stays: split.stays,
      isOneDay: isSameCalendarDayTrip(_startDay, _endDay),
    );
    final bookingDone =
        (split.arrive != null ? 1 : 0) +
        (stayDone ? 1 : 0) +
        (split.depart != null ? 1 : 0);
    final parsedBudget = double.tryParse(
      _budgetCtrl.text.replaceAll(',', '').trim(),
    );

    final tripTitle = defaultTripTitle(
      city: _city.isEmpty ? 'Trip' : _city,
      purpose: _purpose,
      customReason: _reasonCtrl.text,
    );

    void edit(_SetupChapter c) {
      setState(() {
        _returningToReview = true;
        _chapter = c;
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LiveMiniPass(
          title: tripTitle,
          city: _city,
          onwardCity: _departHome ? '' : _onwardCtrl.text.trim(),
          purpose: _purpose,
          scope: _scope,
          dateSummary: _dateSummary,
          crewLabel: _solo ? 'Solo' : '${_friends.length + 1} going',
          budgetText: parsedBudget == null || parsedBudget <= 0
              ? null
              : formatTripMoney(parsedBudget, currencyCode: it.currencyCode),
          expanded: true,
        ),
        const SizedBox(height: AppSpace.s16),
        const TravelSectionLabel(label: 'Tap any section to edit'),
        const SizedBox(height: AppSpace.s8),
        TravelWhiteCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
          child: Column(
            children: [
              TravelCompactRow(
                icon: tripPurposeIcon(_purpose),
                title: tripTitle,
                subtitle:
                    '$_city · ${_scope == TripScope.domestic ? 'Domestic' : 'International'} · $_dateSummary',
                trailingText: 'Edit',
                onTap: () => edit(_SetupChapter.basics),
              ),
              Divider(height: 1, color: context.travel.line),
              TravelCompactRow(
                icon: AppIcons.ticket,
                title: 'Bookings',
                subtitle:
                    '$bookingDone of 3 ready${!_departHome && _onwardCtrl.text.trim().isNotEmpty ? ' · onward ${_onwardCtrl.text.trim()}' : ''}',
                trailingText: bookingDone == 3 ? 'All set' : 'Edit',
                trailingColor: bookingDone == 3 ? t.success : t.warning,
                onTap: () => edit(_SetupChapter.bookings),
              ),
              Divider(height: 1, color: context.travel.line),
              TravelCompactRow(
                icon: AppIcons.checklist,
                title: 'Rides, checklist & docs',
                subtitle: [
                  if (_localCtrl.text.trim().isNotEmpty) _localCtrl.text.trim(),
                  if (it.prepItems.isNotEmpty) '${it.prepItems.length} items',
                  if (_carryIdReminder) 'ID reminder on',
                ].join(' · '),
                trailingText: 'Edit',
                onTap: () => edit(_SetupChapter.prepDocs),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LiveMiniPass extends StatelessWidget {
  const _LiveMiniPass({
    required this.title,
    required this.city,
    required this.onwardCity,
    required this.purpose,
    required this.scope,
    required this.dateSummary,
    required this.crewLabel,
    this.budgetText,
    this.expanded = false,
  });

  final String title;
  final String city;
  final String onwardCity;
  final TripPurpose purpose;
  final TripScope scope;
  final String dateSummary;
  final String crewLabel;
  final String? budgetText;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    return TravelHeroCard(
      padding: EdgeInsets.all(expanded ? AppSpace.s18 : AppSpace.s14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpace.s6,
            runSpacing: AppSpace.s4,
            children: [
              TravelHeroPill(
                label: purpose.label,
                icon: tripPurposeIcon(purpose),
              ),
              TravelHeroPill(
                label: scope == TripScope.international
                    ? 'International'
                    : 'Domestic',
              ),
              TravelHeroPill(label: crewLabel),
              if (budgetText != null) TravelHeroPill(label: budgetText!),
            ],
          ),
          SizedBox(height: expanded ? AppSpace.s14 : AppSpace.s10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                (expanded
                        ? AscentTextStyles.greeting
                        : AscentTextStyles.nowTitle)
                    .copyWith(color: tr.heroInk),
          ),
          Text(
            dateSummary,
            style: AscentTextStyles.meta.copyWith(color: tr.heroMuted),
          ),
          SizedBox(height: expanded ? AppSpace.s14 : AppSpace.s10),
          TravelRouteArc(
            fromLabel: 'Home',
            toLabel: onwardCity.isNotEmpty
                ? onwardCity
                : (city.isEmpty ? 'Destination' : city),
          ),
        ],
      ),
    );
  }
}

class _TimelineBookingSlot extends StatelessWidget {
  const _TimelineBookingSlot({
    required this.step,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.done,
    required this.isLast,
    this.child,
  });

  final String step;
  final String eyebrow;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool done;
  final bool isLast;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left route rail.
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? t.success : t.actionTint,
                    border: Border.all(
                      color: done ? t.success : t.action,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: done
                      ? Icon(AppIcons.check, size: 13, color: t.onAction)
                      : Text(
                          step,
                          style: AscentTextStyles.meta.copyWith(
                            fontSize: 11,
                            color: t.action,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: done ? t.success.withValues(alpha: 0.4) : tr.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.s8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpace.s12),
              child: TravelWhiteCard(
                padding: const EdgeInsets.all(AppSpace.s14),
                borderColor: done ? t.success.withValues(alpha: 0.4) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: done ? t.success : t.action,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          eyebrow,
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: done ? t.success : t.action,
                            letterSpacing: 0.9,
                          ),
                        ),
                        const Spacer(),
                        if (done)
                          const TravelTag(
                            label: 'Done',
                            tone: TravelTagTone.success,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                    if (child != null) ...[
                      const SizedBox(height: AppSpace.s10),
                      child!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DoneCelebration extends StatelessWidget {
  const _DoneCelebration({
    required this.tripName,
    required this.city,
    required this.dateSummary,
    required this.scope,
    required this.purpose,
    required this.startDay,
    required this.onOpenTrip,
    required this.onHome,
  });

  final String tripName;
  final String city;
  final String dateSummary;
  final TripScope scope;
  final TripPurpose purpose;
  final DateTime? startDay;
  final VoidCallback onOpenTrip;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final fmt = DateFormat('d MMM');
    final eveLabel = startDay == null
        ? 'Day before departure'
        : '${fmt.format(startDay!.subtract(const Duration(days: 1)))} evening';
    final dayLabel = startDay == null
        ? 'Departure morning'
        : fmt.format(startDay!);

    return TravelPageShell(
      eyebrow: 'Trip saved',
      title: 'Ready to go',
      onBack: onHome,
      scrollable: true,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AscentButton.primary(label: 'Open trip', onPressed: onOpenTrip),
          const SizedBox(height: AppSpace.s8),
          AscentButton.tonal(label: 'Back to Home', onPressed: onHome),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s10),
          TravelHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: tr.heroPill,
                        borderRadius: AppGeometry.roundedr12,
                      ),
                      child: Icon(
                        AppIcons.checkCircle,
                        color: tr.heroInk,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: AppSpace.s10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ALL SET',
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: tr.heroMuted,
                              letterSpacing: 1.0,
                            ),
                          ),
                          Text(
                            tripName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.nowTitle.copyWith(
                              color: tr.heroInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s16),
                TravelRouteArc(fromLabel: 'Home', toLabel: city),
                const SizedBox(height: AppSpace.s14),
                const TravelTicketDivider(),
                const SizedBox(height: AppSpace.s8),
                Wrap(
                  spacing: AppSpace.s6,
                  runSpacing: AppSpace.s4,
                  children: [
                    TravelHeroPill(label: purpose.label),
                    TravelHeroPill(
                      label: scope == TripScope.international
                          ? 'International'
                          : 'Domestic',
                    ),
                    TravelHeroPill(label: dateSummary),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s18),
          const TravelSectionLabel(label: 'What happens next'),
          const SizedBox(height: AppSpace.s8),
          TravelWhiteCard(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s6),
            child: Column(
              children: [
                TravelCompactRow(
                  icon: AppIcons.checklist,
                  title: 'Now',
                  subtitle:
                      'Skipped bookings & prep tasks wait calmly in Checklist.',
                  showChevron: false,
                ),
                Divider(height: 1, color: tr.line),
                TravelCompactRow(
                  icon: AppIcons.luggage,
                  title: eveLabel,
                  subtitle:
                      'Packing list & physical ID carry reminder wake up.',
                  showChevron: false,
                ),
                Divider(height: 1, color: tr.line),
                TravelCompactRow(
                  icon: AppIcons.flightTakeoff,
                  title: dayLabel,
                  subtitle:
                      'Tap Start trip when you leave — never auto-starts.',
                  showChevron: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s14),
          TravelWhiteCard(
            tinted: true,
            padding: const EdgeInsets.all(AppSpace.s12),
            child: Row(
              children: [
                Icon(AppIcons.shield, size: 18, color: t.success),
                const SizedBox(width: AppSpace.s10),
                Expanded(
                  child: Text(
                    'All tickets & IDs stay encrypted offline on your phone.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
