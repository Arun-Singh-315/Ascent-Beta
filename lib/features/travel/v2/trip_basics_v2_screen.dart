import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'travel_v2_widgets.dart';

/// Screen 2 of 7 — Focused Basics flow (`1 of 4`):
/// - Step 1a: Real month calendar (tap start & return day directly; zero
///   2/4/6 day preset chips).
/// - Step 1b: Netflix-style profile avatars (`You` + past friends + inline
///   `New traveller` look picker; zero bottom popups, zero food/drink fields).
/// - Zero future step rows shown below while filling Basics.
class TripBasicsV2Screen extends ConsumerStatefulWidget {
  const TripBasicsV2Screen({
    super.key,
    this.initialName,
    this.editingTripId,
    this.initialStage,
  });

  final String? initialName;
  final String? editingTripId;
  final int? initialStage;

  @override
  ConsumerState<TripBasicsV2Screen> createState() => _TripBasicsV2ScreenState();
}

class _FriendChoice {
  const _FriendChoice({
    required this.name,
    required this.styleIndex,
    this.existingId,
  });
  final String name;
  final int styleIndex;
  final String? existingId;
}

class _TripBasicsV2ScreenState extends ConsumerState<TripBasicsV2Screen> {
  // 0 = Domestic/International, 1 = Structured route & stops,
  // 2 = Dates, 3 = Who's going
  late int _stage;
  late final TextEditingController _tripName;
  final _startCityCtrl = TextEditingController();
  final _stopCtrl = TextEditingController();
  final _friendName = TextEditingController();
  final List<String> _stops = [];
  bool _roundTrip = true;
  bool _nameEditedManually = false;

  DateTime _visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _start;
  DateTime? _end;
  final List<_FriendChoice> _roster = [];
  final Set<String> _selectedNames = {};
  bool _addingFriend = false;
  int _newLook = 2;
  bool _seededFromTrip = false;
  bool _seededPastFriends = false;
  bool _saving = false;
  TripScope _scope = TripScope.domestic;

  @override
  void initState() {
    super.initState();
    final seed = (widget.initialName ?? '').trim();
    _tripName = TextEditingController(text: seed);
    if (seed.isNotEmpty) {
      _stops.add(seed);
    }
    _stage = (widget.initialStage ?? 0).clamp(0, 3);
  }

  @override
  void dispose() {
    _tripName.dispose();
    _startCityCtrl.dispose();
    _stopCtrl.dispose();
    _friendName.dispose();
    super.dispose();
  }

  void _syncSuggestedTripName() {
    if (_nameEditedManually || _stops.isEmpty) return;
    final unique = <String>[];
    for (final s in _stops) {
      if (!unique.any((u) => u.toLowerCase() == s.toLowerCase())) {
        unique.add(s);
      }
    }
    final suggested = unique.length == 1
        ? unique.first
        : unique.length == 2
        ? '${unique[0]} & ${unique[1]}'
        : '${unique[0]} to ${unique.last}';
    _tripName.text = suggested;
  }

  void _addStop() {
    final city = _stopCtrl.text.trim();
    if (city.isEmpty) return;
    AscentHaptics.lightImpact();
    setState(() {
      _stops.add(city);
      _stopCtrl.clear();
      _syncSuggestedTripName();
    });
  }

  void _moveStop(int from, int to) {
    if (to < 0 || to >= _stops.length) return;
    AscentHaptics.selectionClick();
    setState(() {
      final item = _stops.removeAt(from);
      _stops.insert(to, item);
      _syncSuggestedTripName();
    });
  }

  void _removeStop(int index) {
    if (index < 0 || index >= _stops.length) return;
    AscentHaptics.selectionClick();
    setState(() {
      _stops.removeAt(index);
      _syncSuggestedTripName();
    });
  }

  List<String> get _previewRoute {
    final from = _startCityCtrl.text.trim();
    if (from.isEmpty) return [..._stops];
    return [
      from,
      ..._stops,
      if (_roundTrip && _stops.isNotEmpty) from,
    ];
  }

  String _resolvedTripName() {
    final typed = _tripName.text.trim();
    if (typed.isNotEmpty) return typed;
    if (_stops.isNotEmpty) return _stops.first;
    final from = _startCityCtrl.text.trim();
    return from.isNotEmpty ? from : '';
  }

  void _seedIfReady(List<TripView> trips) {
    if (widget.editingTripId != null && !_seededFromTrip) {
      final editing = trips
          .where((t) => t.id == widget.editingTripId)
          .firstOrNull;
      if (editing != null) {
        _seededFromTrip = true;
        _tripName.text = editing.trip.name;
        _nameEditedManually = true;
        final it = ref.read(tripItineraryProvider(editing.id));
        _scope = it.scope;
        _startCityCtrl.text = it.startCity;
        _stops
          ..clear()
          ..addAll(it.stops);
        _roundTrip = it.roundTrip;
        _start = editing.trip.startDay;
        _end = editing.trip.endDay;
        if (_start != null) {
          _visibleMonth = DateTime(_start!.year, _start!.month);
        }
        for (final p in editing.people) {
          if (p.isMe) continue;
          final key = p.name.trim().toLowerCase();
          if (_roster.every((r) => r.name.toLowerCase() != key)) {
            _roster.add(
              _FriendChoice(
                name: p.name.trim(),
                styleIndex: TravelV2Avatar.pickIndex(p.id),
                existingId: p.id,
              ),
            );
          }
          _selectedNames.add(key);
        }
      }
    }
    if (!_seededPastFriends && trips.isNotEmpty) {
      _seededPastFriends = true;
      for (final t in trips) {
        for (final p in t.people) {
          if (p.isMe) continue;
          final name = p.name.trim();
          if (name.isEmpty) continue;
          final key = name.toLowerCase();
          if (_roster.every((r) => r.name.toLowerCase() != key)) {
            _roster.add(
              _FriendChoice(
                name: name,
                styleIndex: TravelV2Avatar.pickIndex(name.toLowerCase()),
              ),
            );
          }
        }
      }
    }
  }

  void _pickDay(DateTime day) {
    AscentHaptics.selectionClick();
    final d = DateTime(day.year, day.month, day.day);
    setState(() {
      if (_start == null || (_start != null && _end != null)) {
        _start = d;
        _end = null;
      } else if (d.isBefore(_start!)) {
        _end = _start;
        _start = d;
      } else {
        _end = d;
      }
    });
  }

  void _addNewFriend() {
    final name = _friendName.text.trim();
    if (name.isEmpty) return;
    final key = name.toLowerCase();
    AscentHaptics.lightImpact();
    setState(() {
      if (_roster.every((r) => r.name.toLowerCase() != key)) {
        _roster.add(_FriendChoice(name: name, styleIndex: _newLook));
      }
      _selectedNames.add(key);
      _friendName.clear();
      _addingFriend = false;
      _newLook = (_newLook + 1) % 5;
    });
  }

  String _dateLabel() {
    if (_start == null) return 'Dates flexible';
    final s = DateFormat('EEE d MMM').format(_start!);
    if (_end == null || _end == _start) return s;
    return '$s – ${DateFormat('EEE d MMM').format(_end!)}';
  }

  String _compactDateLabel() {
    if (_start == null) return '';
    if (_end == null || _end == _start) {
      return DateFormat('d MMM').format(_start!);
    }
    return _start!.month == _end!.month
        ? '${_start!.day}–${DateFormat('d MMM').format(_end!)}'
        : '${DateFormat('d MMM').format(_start!)} – ${DateFormat('d MMM').format(_end!)}';
  }

  int get _nights => _start != null && _end != null
      ? _end!.difference(_start!).inDays.clamp(0, 365)
      : 0;

  Future<void> _submit() async {
    final name = _resolvedTripName();
    if (name.isEmpty) {
      AscentSnackBar.show(context, message: 'Add at least one stop or trip name.');
      return;
    }
    final chosenFriends = _roster
        .where((r) => _selectedNames.contains(r.name.toLowerCase()))
        .toList();

    setState(() => _saving = true);
    try {
      final svc = ref.read(travelServiceProvider);
      if (widget.editingTripId != null) {
        final id = widget.editingTripId!;
        await svc.editTrip(
          id,
          name: name,
          start: Value(_start),
          end: Value(_end ?? _start),
        );
        final current = await svc.trip(id);
        if (current != null) {
          final existingNames = {
            for (final p in current.people)
              if (!p.isMe) p.name.trim().toLowerCase(): p.id,
          };
          final wanted = {for (final f in chosenFriends) f.name.toLowerCase()};
          for (final f in chosenFriends) {
            if (!existingNames.containsKey(f.name.toLowerCase())) {
              await svc.addPerson(id, f.name);
            }
          }
          for (final entry in existingNames.entries) {
            if (!wanted.contains(entry.key)) {
              await svc.removePerson(entry.value);
            }
          }
        }
        await ref
            .read(tripItineraryProvider(id).notifier)
            .saveStructure(
              scope: _scope,
              startCity: _startCityCtrl.text,
              stops: _stops,
              roundTrip: _roundTrip,
            );
        if (!mounted) return;
        AscentHaptics.lightImpact();
        Navigator.of(context).maybePop(true);
      } else {
        final id = await svc.createTrip(
          name: name,
          start: _start,
          end: _end ?? _start,
          people: [for (final f in chosenFriends) f.name],
        );
        await ref
            .read(tripItineraryProvider(id).notifier)
            .saveStructure(
              scope: _scope,
              startCity: _startCityCtrl.text,
              stops: _stops,
              roundTrip: _roundTrip,
            );
        if (!mounted) return;
        AscentHaptics.lightImpact();
        // Branching lifecycle: International goes through Passport/Visa &
        // essentials first; Domestic skips straight to the common hub!
        if (_scope == TripScope.international) {
          context.pushReplacement('/travel/v2/intl-prep?id=$id');
        } else {
          context.pushReplacement('/travel/v2/bookings?id=$id');
        }
      }
    } catch (e) {
      if (mounted) AscentSnackBar.error(context, message: '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trips = ref.watch(tripsProvider).value ?? const [];
    _seedIfReady(trips);
    final name = _resolvedTripName();
    final totalGoing = 1 + _selectedNames.length;
    final isIntl = _scope == TripScope.international;
    final centerPill = [
      name.isEmpty ? 'New trip' : name,
      if (_stage >= 2 && _compactDateLabel().isNotEmpty) _compactDateLabel(),
    ].join(' · ');
    final backLabel = switch (_stage) {
      0 => 'Travel',
      1 => 'Type',
      2 => 'Route',
      _ => 'Dates',
    };

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(
              backLabel: backLabel,
              onBack: () {
                if (_stage > 0) {
                  setState(() => _stage -= 1);
                } else {
                  Navigator.of(context).maybePop();
                }
              },
              centerLabel: centerPill,
              trailingText: 'Step ${_stage + 1} of 4',
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s12,
                  AppSpace.s20,
                  AppSpace.s20,
                ),
                child: switch (_stage) {
                  0 => _buildScopeStage(context),
                  1 => _buildRouteStage(context),
                  2 => _buildDatesStage(context),
                  _ => _buildCrewStage(context),
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                12,
                AppSpace.s20,
                16,
              ),
              decoration: BoxDecoration(
                color: p.page,
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    [
                      isIntl ? 'International' : 'Domestic',
                      if (_stops.isNotEmpty)
                        '${_stops.length} ${_stops.length == 1 ? 'stop' : 'stops'}',
                      if (_stage >= 2 && _start != null) _compactDateLabel(),
                      if (_stage == 3) '$totalGoing going',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 9),
                  if (_stage == 0)
                    TravelV2Button(
                      'Next: Route & stops ›',
                      key: const ValueKey('basics_next_route'),
                      onTap: () => setState(() => _stage = 1),
                    )
                  else if (_stage == 1)
                    TravelV2Button(
                      'Next: Dates ›',
                      key: const ValueKey('basics_next_dates'),
                      onTap: () {
                        // Auto-commit any pending stop typed into the input box!
                        if (_stopCtrl.text.trim().isNotEmpty) {
                          _stops.add(_stopCtrl.text.trim());
                          _stopCtrl.clear();
                          _syncSuggestedTripName();
                        }
                        if (_resolvedTripName().isEmpty) {
                          AscentSnackBar.show(
                            context,
                            message: 'Add at least one stop or trip name.',
                          );
                          return;
                        }
                        setState(() => _stage = 2);
                      },
                    )
                  else if (_stage == 2)
                    TravelV2Button(
                      'Next: Who\'s going ›',
                      key: const ValueKey('basics_next_crew'),
                      onTap: () => setState(() => _stage = 3),
                    )
                  else
                    TravelV2Button(
                      _saving
                          ? 'Saving…'
                          : widget.editingTripId != null
                          ? 'Save changes'
                          : isIntl
                          ? 'Next: Passport & Visa ›'
                          : 'Next: Tickets & Hotels ›',
                      key: const ValueKey('basics_save_continue'),
                      accentLeaf: true,
                      onTap: _saving ? null : _submit,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScopeStage(BuildContext context) {
    final p = context.travel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What kind of trip\nare you planning?',
          style: AscentTextStyles.screenTitle.copyWith(
            color: p.ink,
            fontSize: 27,
            height: 1.12,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'We’ll run the right steps for your trip before booking tickets and hotels.',
          style: AscentTextStyles.meta.copyWith(
            color: p.soft,
            fontSize: 13.5,
            height: 1.38,
          ),
        ),
        const SizedBox(height: 22),
        _ScopeOptionCard(
          key: const ValueKey('basics_scope_domestic'),
          icon: AppIcons.train,
          title: 'Domestic',
          subtitle: 'Within India',
          stepsLine: 'Route & stops → Dates → Crew → Tickets, Hotels & ID Docs',
          selected: _scope == TripScope.domestic,
          accent: p.leaf,
          accentInk: p.leafInk,
          onTap: () {
            AscentHaptics.selectionClick();
            setState(() => _scope = TripScope.domestic);
          },
        ),
        const SizedBox(height: 12),
        _ScopeOptionCard(
          key: const ValueKey('basics_scope_international'),
          icon: AppIcons.flight,
          title: 'International',
          subtitle: 'Outside India',
          stepsLine:
              'Route & stops → Dates → Crew → Passport & Visa → Essentials → Flights, Hotels & Docs',
          selected: _scope == TripScope.international,
          accent: p.honey,
          accentInk: p.ink,
          onTap: () {
            AscentHaptics.selectionClick();
            setState(() => _scope = TripScope.international);
          },
        ),
      ],
    );
  }

  Widget _buildRouteStage(BuildContext context) {
    final p = context.travel;
    final route = _previewRoute;
    final legCount = route.length >= 2 ? route.length - 1 : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Where are you\ngoing?',
          style: AscentTextStyles.screenTitle.copyWith(
            color: p.ink,
            fontSize: 27,
            height: 1.12,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Add your starting city and each stop in order. We’ll create ticket and hotel slots automatically.',
          style: AscentTextStyles.meta.copyWith(
            color: p.soft,
            fontSize: 13.2,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 18),

        // 1. Starting city
        TravelV2SectionLabel('Leaving from'),
        TravelV2Card(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
          radius: 15,
          child: TextField(
            key: const ValueKey('basics_start_city_input'),
            controller: _startCityCtrl,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            style: AscentTextStyles.cardTitle.copyWith(
              color: p.ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'e.g. Bhopal (optional)',
              hintStyle: TextStyle(color: p.soft),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              fillColor: Colors.transparent,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 2. Ordered stops
        TravelV2SectionLabel(
          'Stops',
          trailing: _stops.isEmpty ? 'Add at least 1' : '${_stops.length} added',
        ),
        TravelV2Card(
          child: Column(
            children: [
              for (var i = 0; i < _stops.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.line.withValues(alpha: 0.7)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.leaf.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: AscentTextStyles.meta.copyWith(
                            color: p.leafInk,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _stops[i],
                          style: AscentTextStyles.meta.copyWith(
                            color: p.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (i > 0)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 30,
                            minHeight: 30,
                          ),
                          onPressed: () => _moveStop(i, i - 1),
                          icon: Icon(
                            AppIcons.arrowUpward,
                            size: 15,
                            color: p.soft,
                          ),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 30,
                          minHeight: 30,
                        ),
                        onPressed: () => _removeStop(i),
                        icon: Icon(AppIcons.close, size: 16, color: p.soft),
                      ),
                    ],
                  ),
                ),
              ],
              if (_stops.isNotEmpty) Divider(height: 1, color: p.line),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('basics_add_stop_input'),
                        controller: _stopCtrl,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addStop(),
                        style: AscentTextStyles.body.copyWith(
                          color: p.ink,
                          fontSize: 14.2,
                        ),
                        decoration: InputDecoration(
                          hintText: _stops.isEmpty
                              ? _scope == TripScope.international
                                    ? 'Add first city or country (e.g. Tokyo)'
                                    : 'Add first stop (e.g. Delhi)'
                              : 'Add next stop (e.g. Rishikesh, Delhi)',
                          hintStyle: TextStyle(color: p.soft, fontSize: 13.2),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          fillColor: Colors.transparent,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TravelV2Button(
                      '+ Add',
                      key: const ValueKey('basics_add_stop_btn'),
                      compact: true,
                      accentLeaf: true,
                      onTap: _addStop,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Round trip switch + live preview
        if (_startCityCtrl.text.trim().isNotEmpty && _stops.isNotEmpty)
          TravelV2Card(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            radius: 15,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Returning to ${_startCityCtrl.text.trim()}',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.4,
                            ),
                          ),
                          Text(
                            '$legCount ${legCount == 1 ? 'ticket' : 'tickets'} · ${_stops.length} ${_stops.length == 1 ? 'hotel' : 'hotels'}',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.soft,
                              fontSize: 11.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _roundTrip,
                      onChanged: (v) => setState(() => _roundTrip = v),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Divider(height: 1, color: p.line.withValues(alpha: 0.6)),
                const SizedBox(height: 7),
                Text(
                  route.join(' → '),
                  style: AscentTextStyles.meta.copyWith(
                    color: p.leafInk,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.2,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),

        // 4. Separate editable Trip name
        TravelV2SectionLabel('Trip name'),
        TravelV2Card(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
          radius: 15,
          child: TextField(
            key: const ValueKey('basics_city_input'),
            controller: _tripName,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              _nameEditedManually = true;
              setState(() {});
            },
            style: AscentTextStyles.cardTitle.copyWith(
              color: p.ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'e.g. Uttarakhand getaway',
              hintStyle: TextStyle(color: p.soft),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              fillColor: Colors.transparent,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDatesStage(BuildContext context) {
    final p = context.travel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'When are you\ntravelling?',
          style: AscentTextStyles.screenTitle.copyWith(
            color: p.ink,
            fontSize: 27,
            height: 1.12,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Tap your start day and return day on the calendar.',
          style: AscentTextStyles.meta.copyWith(color: p.soft, fontSize: 13.5),
        ),
        const SizedBox(height: 18),
        _MonthCalendar(
          month: _visibleMonth,
          start: _start,
          end: _end,
          onPrev: () => setState(
            () => _visibleMonth = DateTime(
              _visibleMonth.year,
              _visibleMonth.month - 1,
            ),
          ),
          onNext: () => setState(
            () => _visibleMonth = DateTime(
              _visibleMonth.year,
              _visibleMonth.month + 1,
            ),
          ),
          onPick: _pickDay,
        ),
        const SizedBox(height: 14),
        TravelV2Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          radius: 16,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dateLabel(),
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: p.ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _start == null
                          ? 'Optional — you can pick later'
                          : 'Selected by you · ${_nights + 1} ${_nights == 0 ? 'day' : 'days'}',
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (_start != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.leaf.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.leaf),
                  ),
                  child: Text(
                    _nights == 0
                        ? 'Day trip'
                        : '$_nights ${_nights == 1 ? 'night' : 'nights'}',
                    style: AscentTextStyles.meta.copyWith(
                      color: p.leafInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () {
              setState(() {
                _start = null;
                _end = null;
                _stage = 3;
              });
            },
            child: Text(
              'Dates not decided yet? Skip for now',
              style: AscentTextStyles.meta.copyWith(
                color: p.soft,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCrewStage(BuildContext context) {
    final p = context.travel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Who\'s coming\nwith you?',
          style: AscentTextStyles.screenTitle.copyWith(
            color: p.ink,
            fontSize: 27,
            height: 1.12,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Pick friends or add someone new with their own icon.',
          style: AscentTextStyles.meta.copyWith(color: p.soft, fontSize: 13.5),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 18,
          runSpacing: 16,
          children: [
            _AvatarTile(
              name: 'You',
              seed: 'you-self',
              styleIndex: 0,
              selected: true,
              onTap: () {},
            ),
            for (final f in _roster)
              _AvatarTile(
                name: f.name,
                seed: f.name,
                styleIndex: f.styleIndex,
                selected: _selectedNames.contains(f.name.toLowerCase()),
                onTap: () {
                  AscentHaptics.selectionClick();
                  setState(() {
                    final k = f.name.toLowerCase();
                    if (!_selectedNames.remove(k)) _selectedNames.add(k);
                  });
                },
              ),
            InkWell(
              key: const ValueKey('basics_add_friend_tile'),
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _addingFriend = !_addingFriend),
              child: SizedBox(
                width: 78,
                child: Column(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _addingFriend ? p.leaf : p.line,
                          width: 1.5,
                        ),
                      ),
                      child: Icon(
                        _addingFriend ? AppIcons.close : AppIcons.add,
                        size: 26,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Add new',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_addingFriend) ...[
          const SizedBox(height: 20),
          TravelV2Card(
            padding: const EdgeInsets.all(14),
            borderColor: p.leaf.withValues(alpha: .55),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'NEW TRAVELLER',
                        style: AscentTextStyles.eyebrow.copyWith(
                          fontSize: 11,
                          letterSpacing: .8,
                          color: p.soft,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _addingFriend = false),
                      child: Text(
                        'Cancel',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: p.page,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.line),
                        ),
                        alignment: Alignment.centerLeft,
                        child: TextField(
                          key: const ValueKey('basics_friend_name_input'),
                          controller: _friendName,
                          autofocus: true,
                          textCapitalization: TextCapitalization.words,
                          onSubmitted: (_) => _addNewFriend(),
                          style: AscentTextStyles.body.copyWith(
                            color: p.ink,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Friend\'s name',
                            hintStyle: TextStyle(color: p.soft),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            errorBorder: InputBorder.none,
                            focusedErrorBorder: InputBorder.none,
                            filled: false,
                            fillColor: Colors.transparent,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TravelV2Button(
                      'Add',
                      key: const ValueKey('basics_friend_save'),
                      compact: true,
                      accentLeaf: true,
                      onTap: _addNewFriend,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Choose their look',
                  style: AscentTextStyles.meta.copyWith(
                    color: p.soft,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < 5; i++)
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => _newLook = i),
                        child: TravelV2Avatar(
                          name: 'Look $i',
                          styleIndex: i,
                          size: 40,
                          selected: _newLook == i,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ScopeOptionCard extends StatelessWidget {
  const _ScopeOptionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.stepsLine,
    required this.selected,
    required this.accent,
    required this.accentInk,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String stepsLine;
  final bool selected;
  final Color accent;
  final Color accentInk;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return TravelV2Card(
      borderColor: selected ? accent : p.line,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected ? accent.withValues(alpha: 0.18) : p.page,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: selected ? accent : p.line),
                ),
                child: Icon(icon, size: 21, color: selected ? accentInk : p.ink),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: p.ink,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          subtitle,
                          style: AscentTextStyles.meta.copyWith(
                            color: p.soft,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      stepsLine,
                      style: AscentTextStyles.meta.copyWith(
                        color: selected ? accentInk : p.soft,
                        fontSize: 12.2,
                        height: 1.35,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? AppIcons.checkCircle : AppIcons.radioButtonUnchecked,
                size: 20,
                color: selected ? accentInk : p.line,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvatarTile extends StatelessWidget {
  const _AvatarTile({
    required this.name,
    required this.seed,
    required this.styleIndex,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String seed;
  final int styleIndex;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            TravelV2Avatar(
              name: name,
              seed: seed,
              styleIndex: styleIndex,
              size: 68,
              selected: selected,
              showCheck: selected,
              dimmed: !selected,
            ),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: selected ? p.ink : p.soft,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 12.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.month,
    required this.start,
    required this.end,
    required this.onPrev,
    required this.onNext,
    required this.onPick,
  });

  final DateTime month;
  final DateTime? start;
  final DateTime? end;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = context.travel;
    final first = DateTime(month.year, month.month, 1);
    final lead = (first.weekday - DateTime.monday) % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cellCount = ((lead + daysInMonth + 6) ~/ 7) * 7;

    bool sameDay(DateTime a, DateTime? b) =>
        b != null && a.year == b.year && a.month == b.month && a.day == b.day;

    return TravelV2Card(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      radius: 22,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    DateFormat('MMMM yyyy').format(month),
                    style: AscentTextStyles.cardTitle.copyWith(
                      color: p.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              _CalArrow(icon: AppIcons.arrowBackIosNew, onTap: onPrev),
              const SizedBox(width: 6),
              _CalArrow(icon: AppIcons.chevronRight, onTap: onNext),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      d,
                      style: AscentTextStyles.meta.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.soft,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: cellCount,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              childAspectRatio: 1.05,
            ),
            itemBuilder: (_, i) {
              final offset = i - lead;
              final date = DateTime(month.year, month.month, offset + 1);
              final inMonth = date.month == month.month;
              final isStart = sameDay(date, start);
              final isEnd = sameDay(date, end);
              final inRange =
                  start != null &&
                  end != null &&
                  date.isAfter(start!) &&
                  date.isBefore(end!);

              return InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onPick(date),
                child: Container(
                  decoration: BoxDecoration(
                    color: (inRange || isStart || isEnd)
                        ? p.leaf.withValues(alpha: .16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.horizontal(
                      left: isStart || (inRange && date.weekday == 1)
                          ? const Radius.circular(999)
                          : Radius.zero,
                      right: isEnd || (inRange && date.weekday == 7)
                          ? const Radius.circular(999)
                          : Radius.zero,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: (isStart || isEnd)
                        ? BoxDecoration(color: t.action, shape: BoxShape.circle)
                        : null,
                    child: Text(
                      '${date.day}',
                      style: AscentTextStyles.meta.copyWith(
                        fontSize: 13.5,
                        fontWeight: (isStart || isEnd || inRange)
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: (isStart || isEnd)
                            ? t.onAction
                            : inMonth
                            ? p.ink
                            : p.soft.withValues(alpha: .42),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CalArrow extends StatelessWidget {
  const _CalArrow({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: p.line),
        ),
        child: Icon(icon, size: 13, color: p.ink),
      ),
    );
  }
}
