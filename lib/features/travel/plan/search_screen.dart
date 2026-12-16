import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/travel/nearby_finder.dart' show metersBetween;
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_ask.dart';
import '../../../core/travel/trip_draft.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../core/travel/trip_scout.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/travel_look.dart';
import 'plan_look.dart';

enum SearchFor {
  /// Where to go: opens the plan.
  trip,

  /// Where the trip starts: hands the place back.
  from,
}

/// Type any place, or a whole line. Answers rise from the box as you type.
class TripSearchScreen extends ConsumerStatefulWidget {
  const TripSearchScreen({
    super.key,
    this.purpose = SearchFor.trip,
    this.weekend = false,
    this.near = false,
    this.tripId,
    this.text,
  });

  /// Planning the days of a trip that is already there, and its name.
  final String? tripId, text;
  final SearchFor purpose;

  /// Opened from "This weekend" or "Near me".
  final bool weekend, near;

  @override
  ConsumerState<TripSearchScreen> createState() => _TripSearchScreenState();
}

class _TripSearchScreenState extends ConsumerState<TripSearchScreen> {
  final _text = TextEditingController();
  Timer? _pause;
  List<PlacePick> _found = const [];
  String? _note;
  bool _busy = false, _going = false;
  int _ask = 0;
  TripAsk? _read;

  bool get _trip => widget.purpose == SearchFor.trip;

  @override
  void initState() {
    super.initState();
    if (widget.near) unawaited(_nearMe());
    if (widget.weekend) unawaited(_weekend());
    if (widget.text case final t? when t.trim().isNotEmpty) {
      _text.text = t;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _typed(t);
      });
    }
  }

  @override
  void dispose() {
    _pause?.cancel();
    _text.dispose();
    super.dispose();
  }

  TripAsk _parse(String v) {
    final a = parseTripAsk(v, DateTime.now());
    if (!widget.weekend || a.start != null) return a;
    final w = parseTripAsk('this weekend', DateTime.now());
    return TripAsk(
      place: a.place,
      from: a.from,
      start: w.start,
      days: a.days ?? w.days,
      people: a.people,
      alone: a.alone,
    );
  }

  void _typed(String v) {
    _pause?.cancel();
    final a = _parse(v);
    setState(() {
      _read = a;
      _note = null;
      if (a.place.length < 2) {
        _found = const [];
        _busy = false;
      }
    });
    if (a.place.length < 2) return;
    _pause = Timer(const Duration(milliseconds: 380), () => _look(a.place));
  }

  Future<void> _look(String place) async {
    final mine = ++_ask;
    setState(() => _busy = true);
    try {
      final r = await ref.read(tripScoutProvider).suggest(place);
      if (!mounted || mine != _ask) return;
      setState(() {
        _found = r;
        _busy = false;
        _note = r.isEmpty
            ? 'No place by that name yet. Check the spelling, or press the arrow to look wider.'
            : null;
      });
    } catch (_) {
      if (!mounted || mine != _ask) return;
      setState(() {
        _busy = false;
        _note = 'No signal. Places need a connection the first time.';
      });
    }
  }

  Future<void> _nearMe() async {
    setState(() => _busy = true);
    final here = await ref.read(hereLocatorProvider).locate();
    if (!mounted) return;
    final at = here.fix;
    if (at == null) {
      setState(() {
        _busy = false;
        _note = 'Your location is off or not allowed. Type a place instead.';
      });
      return;
    }
    final home = PlacePick(
      name: here.guesses.firstOrNull?.area ?? 'here',
      lat: at.lat,
      lon: at.lon,
      india: at.lat > 6 && at.lat < 37.5 && at.lon > 68 && at.lon < 97.5,
    );
    await _ideas(home);
  }

  /// Ideas for a weekend: what is worth a short drive from where trips
  /// usually start. Says nothing until that is known.
  Future<void> _weekend() async {
    final home = travelHome(ref.read(sharedPreferencesProvider));
    if (home == null) return;
    setState(() => _busy = true);
    await _ideas(
      PlacePick(
        name: home.name,
        lat: home.lat,
        lon: home.lon,
        india: home.india,
        wide: true,
      ),
      outing: true,
    );
  }

  Future<void> _ideas(PlacePick home, {bool outing = false}) async {
    try {
      final all = await ref.read(tripScoutProvider).around(home);
      bool away(PlacePick x) =>
          metersBetween(home.lat, home.lon, x.lat, x.lon) > 8000;
      // A weekend is for getting out of town; the town itself comes after.
      final places = outing
          ? [...all.where(away), ...all.where((x) => !away(x))]
          : all;
      if (!mounted || _text.text.isNotEmpty) return;
      setState(() {
        _busy = false;
        _found = places;
        _note = places.isEmpty
            ? 'Nothing known close by. Type a place instead.'
            : null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'No signal. Try again when you’re online.';
        });
      }
    }
  }

  Future<void> _go([PlacePick? pick]) async {
    if (_going) return;
    final a = _parse(_text.text);
    if (pick == null && a.place.length < 2) {
      setState(() => _note = 'Where to? Type a town, a temple or a beach.');
      return;
    }
    _pause?.cancel();
    _ask++;
    AscentHaptics.lightImpact();
    if (pick == null) {
      setState(() {
        _going = true;
        _note = null;
      });
      try {
        pick = await ref.read(tripScoutProvider).locate(a.place);
      } catch (_) {
        if (mounted) {
          setState(() {
            _going = false;
            _note = 'No signal. Places need a connection the first time.';
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => _going = false);
      if (pick == null) {
        setState(
          () =>
              _note = 'I can’t find “${a.place}”. Try the nearest town’s name.',
        );
        return;
      }
    }
    if (!_trip) {
      Navigator.of(context).pop(pick);
      return;
    }
    FocusScope.of(context).unfocus();
    PlacePick? from;
    if (a.from case final said?) {
      setState(() => _going = true);
      try {
        from = await ref.read(tripScoutProvider).locate(said);
      } catch (_) {
        // The usual start stands in; the cover lets them change it.
      }
      if (!mounted) return;
      setState(() => _going = false);
    }
    await ref
        .read(tripDraftProvider.notifier)
        .begin(pick, ask: a, from: from, tripId: widget.tripId);
    if (!mounted) return;
    context.open('/travel/plan/cover');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final heard = _read == null ? null : _heard(_read!);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: TravelPalette.dark.page,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const InvitePhoto(),
            const PhotoShade(low: .9),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: TravelRoundButton(
                        icon: AppIcons.arrowBack,
                        label: 'Back',
                        onPhoto: true,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: _Grow(
                        child: _found.isEmpty && _note == null && !_busy
                            ? const SizedBox(width: double.infinity)
                            : Container(
                                width: double.infinity,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.s12,
                                ),
                                decoration: BoxDecoration(
                                  color: p.card,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: ListView(
                                  key: const ValueKey('place_list'),
                                  shrinkWrap: true,
                                  reverse: true,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  children: [
                                    for (final (i, x) in _found.indexed)
                                      TravelRow(
                                        key: ValueKey('place_$i'),
                                        line: i > 0,
                                        leading: PhotoThumb(x.photo, size: 48),
                                        title: x.name,
                                        sub: x.about,
                                        onTap: () => _go(x),
                                      ),
                                    if (_note != null)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        child: Text(
                                          _note!,
                                          style: travelStrong(context),
                                        ),
                                      ),
                                    if (_busy && _found.isEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        child: Text(
                                          widget.near && _text.text.isEmpty
                                              ? 'Looking around you…'
                                              : 'Looking…',
                                          style: travelBody(context),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  ),
                  if (heard != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
                      child: Text(
                        heard,
                        key: const ValueKey('place_heard'),
                        style: onPhotoSmall(context),
                      ),
                    ),
                  Padding(
                    // Keeps the field itself when the line above appears;
                    // a new one would drop the letter being typed.
                    key: const ValueKey('place_box'),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: PlaceBox(
                      onGo: _going ? null : _go,
                      busy: _going,
                      child: TextField(
                        key: const ValueKey('place_text'),
                        controller: _text,
                        autofocus: !widget.near,
                        textInputAction: TextInputAction.go,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: _typed,
                        onSubmitted: (_) => _go(),
                        cursorColor: p.leafInk,
                        style: AscentTextStyles.row.copyWith(
                          color: p.ink,
                          fontSize: 18,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          hintText: !_trip
                              ? 'Where do you start from?'
                              : widget.weekend
                              ? 'Where this weekend?'
                              : 'Type any place',
                          hintStyle: AscentTextStyles.row.copyWith(
                            color: p.soft,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Fri 25 Dec, 3 days, with Neha": so a misread date is seen at once.
  String? _heard(TripAsk a) {
    if (!_trip) return null;
    final parts = [
      if (a.from != null) 'from ${a.from}',
      if (a.start != null) planDay.format(a.start!),
      if (a.days != null) countOf(a.days!, 'day'),
      if (a.people.isNotEmpty) 'with ${a.people.join(', ')}',
      if (a.alone) 'on your own',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

/// Grows and shrinks with its list; at once when animations are off.
class _Grow extends StatelessWidget {
  const _Grow({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: child,
        );
}

/// The white pill with its round arrow.
class PlaceBox extends StatelessWidget {
  const PlaceBox({
    super.key,
    required this.child,
    required this.onGo,
    this.onTap,
    this.busy = false,
  });
  final Widget child;
  final VoidCallback? onGo, onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(32),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 7, 6),
            child: Row(
              children: [
                Expanded(child: child),
                const SizedBox(width: 8),
                SizedBox.square(
                  dimension: 46,
                  child: busy
                      ? Padding(
                          padding: const EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: p.leafInk,
                          ),
                        )
                      : IconButton.filled(
                          key: const ValueKey('place_go'),
                          tooltip: 'Go',
                          onPressed: onGo,
                          style: IconButton.styleFrom(
                            backgroundColor: p.leaf,
                            foregroundColor: TravelPalette.onLeaf,
                          ),
                          icon: const Icon(AppIcons.arrowForward, size: 21),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
