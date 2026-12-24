import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../core/travel/trip_share.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import '../journey/trip_done.dart';
import '../plan/plan_look.dart';
import '../plan/plan_steps.dart';
import '../plan/search_screen.dart' show PlaceBox;
import 'ready_screen.dart';

enum _Tab { before, during, home }

/// The trip's lists: before, during and going home. Each is ready made;
/// anything can be added, given to someone, or swiped away.
class ListsScreen extends ConsumerStatefulWidget {
  const ListsScreen({super.key, required this.id, this.tab});
  final String id;

  /// "during" or "home"; otherwise the one that fits today.
  final String? tab;
  @override
  ConsumerState<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends ConsumerState<ListsScreen> {
  final _text = TextEditingController();
  _Tab? _at;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  _Tab _first(TripPlan p) {
    final asked = _Tab.values.where((t) => t.name == widget.tab).firstOrNull;
    if (asked != null) return asked;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return today.isBefore(p.start)
        ? _Tab.before
        : !today.isBefore(p.days.last)
        ? _Tab.home
        : _Tab.during;
  }

  Future<void> _add(TripPlan p, _Tab at) async {
    final t = _text.text;
    if (t.trim().isEmpty) return;
    AscentHaptics.lightImpact();
    _text.clear();
    await ref.read(tripCheckServiceProvider).add(p.id, switch (at) {
      _Tab.before => CheckPhase.bags,
      _Tab.during => CheckPhase.during,
      _Tab.home => CheckPhase.leaving,
    }, t);
  }

  DateTime _dayFor(TripPlan p, _Tab at) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return switch (at) {
      _Tab.before => () {
        final eve = p.start.subtract(const Duration(days: 1));
        return eve.isBefore(today) ? today : eve;
      }(),
      _Tab.during => today,
      _Tab.home => p.days.last.isBefore(today) ? today : p.days.last,
    };
  }

  Future<void> _pushToThings(
    TripPlan p,
    _Tab at,
    List<TripCheckRow> list,
  ) async {
    final service = ref.read(tripCheckServiceProvider);
    final day = _dayFor(p, at);
    final created = await service.pushToThings(
      tripName: p.trip.trip.name,
      items: list,
      forDay: day,
    );
    if (!mounted) return;
    AscentHaptics.lightImpact();
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final dayLabel = day == today
        ? 'today'
        : DateFormat('EEE d MMM').format(day);
    if (created.isEmpty) {
      AscentSnackBar.show(context, message: 'Already in Things for $dayLabel');
      return;
    }
    AscentSnackBar.undo(
      context,
      message:
          'Added ${created.length} ${created.length == 1 ? 'item' : 'items'} to Things for $dayLabel',
      onUndo: () => service.removePushedTasks(created),
    );
  }

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      final c = context.travel;
      final at = _at ??= _first(p);
      final checks = ref.watch(tripChecksProvider(p.id)).value ?? const [];
      final list = checks
          .where(
            (r) => switch (at) {
              _Tab.before =>
                r.phase == CheckPhase.bags.name ||
                    r.phase == CheckPhase.home.name,
              _Tab.during => r.phase == CheckPhase.during.name,
              _Tab.home => r.phase == CheckPhase.leaving.name,
            },
          )
          .toList();
      final done = list.where((r) => r.doneAt != null).length;
      final why = packingWhy(p);
      final group = p.trip.people.length > 1;
      Widget heading(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 2),
        child: Text(t, style: travelHead(context, size: 18)),
      );
      return PhotoStep(
        photo: switch (at) {
          _Tab.before => p.row.photo,
          _Tab.during =>
            p.stops.where((s) => s.photo != null).firstOrNull?.photo ??
                p.row.photo,
          _Tab.home =>
            p.stops.where((s) => s.photo != null).lastOrNull?.photo ??
                p.row.photo,
        },
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(33),
              ),
              child: PlaceBox(
                onGo: () => _add(p, at),
                child: TextField(
                  key: const ValueKey('list_text'),
                  controller: _text,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _add(p, at),
                  cursorColor: c.leafInk,
                  style: AscentTextStyles.row.copyWith(
                    color: c.ink,
                    fontSize: 16.5,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    hintText: 'Add anything else',
                    hintStyle: AscentTextStyles.row.copyWith(
                      color: c.soft,
                      fontSize: 16.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TravelButtons([
              TravelButton(
                'Share list',
                key: const ValueKey('list_share'),
                look: TravelButtonLook.honey,
                onTap: list.isEmpty
                    ? null
                    : () => showShareMenu(
                        context,
                        listShareText(p, list),
                        title: 'Share the list',
                      ),
              ),
              if (at == _Tab.before)
                TravelButton(
                  'Last check',
                  key: const ValueKey('list_check'),
                  onTap: () => context.open('/travel/plan/check?id=${p.id}'),
                )
              else
                TravelButton(
                  'Back to the trip',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
            ]),
          ],
        ),
        children: [
          Text(switch (at) {
            _Tab.before => why.title,
            _Tab.during => 'Small things for today',
            _Tab.home =>
              p.row.ownStay
                  ? 'Before you head home'
                  : 'Before you leave the hotel',
          }, style: travelTitle(context)),
          if (at == _Tab.before) ...[
            const SizedBox(height: 4),
            Text(why.sub, style: travelSmall(context)),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (t, name) in const [
                (_Tab.before, 'Before'),
                (_Tab.during, 'During'),
                (_Tab.home, 'Going home'),
              ])
                TravelChip(
                  name,
                  key: ValueKey('list_${t.name}'),
                  on: t == at,
                  onTap: () => setState(() => _at = t),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                '$done of ${list.length} done',
                style: travelStrong(context).copyWith(color: c.leafInk),
              ),
              if (group)
                Text(
                  'Tap a face to give it to someone',
                  style: travelSmall(context),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: LinearProgressIndicator(
              value: list.isEmpty ? 0 : done / list.length,
              minHeight: 7,
              color: c.leaf,
              backgroundColor: c.leafTint,
            ),
          ),
          if (list.any((r) => r.doneAt == null)) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TravelChip(
                () {
                  final day = _dayFor(p, at);
                  final n = DateTime.now();
                  final today = DateTime(n.year, n.month, n.day);
                  return day == today
                      ? 'Push open items to Today’s To-dos'
                      : 'Push open items to ${DateFormat('EEE d MMM').format(day)}';
                }(),
                key: const ValueKey('list_push_things'),
                icon: AppIcons.addTask,
                onTap: () => _pushToThings(p, at, list),
              ),
            ),
          ],
          if (at == _Tab.before) ...[
            for (final group in _beforeGroups(list)) ...[
              heading(group.$1),
              for (final r in group.$2) CheckRow(row: r, people: p.trip.people),
            ],
          ] else ...[
            for (final r in list.where((r) => r.phase != CheckPhase.home.name))
              CheckRow(row: r, people: p.trip.people),
          ],
          if (at == _Tab.before &&
              list.any((r) => r.phase == CheckPhase.home.name)) ...[
            heading('At home'),
            for (final r in list.where((r) => r.phase == CheckPhase.home.name))
              CheckRow(row: r, people: p.trip.people),
          ],
        ],
      );
    },
  );
}

/// Groups Before-trip items into crisp scannable sections (Screen 5 note).
List<(String, List<TripCheckRow>)> _beforeGroups(List<TripCheckRow> list) {
  final docs = <TripCheckRow>[];
  final meds = <TripCheckRow>[];
  final tickets = <TripCheckRow>[];
  final bags = <TripCheckRow>[];
  for (final r in list.where((r) => r.phase != CheckPhase.home.name)) {
    final t = r.title.toLowerCase();
    if (t.contains('id ') ||
        t.contains('passport') ||
        t.contains('visa') ||
        t.contains('card')) {
      docs.add(r);
    } else if (t.contains('medicine') ||
        t.contains('dose') ||
        t.contains('tablet') ||
        t.contains('pill')) {
      meds.add(r);
    } else if (t.contains('ticket') ||
        t.contains('qr') ||
        t.contains('pdf') ||
        t.contains('boarding')) {
      tickets.add(r);
    } else {
      bags.add(r);
    }
  }
  return [
    if (docs.isNotEmpty) ('Documents & ID (${docs.length})', docs),
    if (meds.isNotEmpty) ('Medicines (${meds.length})', meds),
    if (tickets.isNotEmpty) ('Tickets & QR (${tickets.length})', tickets),
    if (bags.isNotEmpty) ('Packing (${bags.length})', bags),
  ];
}

// ── The last check ────────────────────────────────────────────────────────

/// Whatever is still open, one question at a time.
class LastCheckScreen extends ConsumerStatefulWidget {
  const LastCheckScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<LastCheckScreen> createState() => _LastCheckScreenState();
}

class _LastCheckScreenState extends ConsumerState<LastCheckScreen> {
  /// Fixed when it opens, so ticking one doesn't shuffle the rest.
  List<TripCheckRow>? _all;
  final _later = <TripCheckRow>[];
  int _at = 0;

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      final got = ref.watch(tripChecksProvider(p.id)).value;
      if (_all == null && got != null && got.isNotEmpty) {
        _all = [
          for (final r in got)
            if (r.doneAt == null &&
                CheckPhase.before.any((x) => x.name == r.phase))
              r,
        ];
      }
      final all = _all ?? const <TripCheckRow>[];
      final pics = [
        for (final s in p.stops)
          if (s.photo != null) s.photo,
        p.row.photo,
      ];
      final photo = pics[_at % pics.length];
      if (_all != null && _at >= all.length) {
        return PhotoPage(
          photo: p.row.photo,
          children: [
            Text(
              _later.isEmpty ? 'You’re ready' : 'Almost ready',
              style: onPhotoTitle(context, 40),
            ),
            const SizedBox(height: 8),
            Text(
              _later.isEmpty
                  ? 'Nothing left but to go.'
                  : 'Still open: ${_later.map((r) => r.title).join(', ')}.',
              style: onPhotoBody(context),
            ),
            const SizedBox(height: 18),
            if (_later.isNotEmpty) ...[
              TravelButton(
                'Go through them again',
                key: const ValueKey('check_again'),
                look: TravelButtonLook.photo,
                onTap: () => setState(() {
                  _all = [..._later];
                  _later.clear();
                  _at = 0;
                }),
              ),
              const SizedBox(height: 10),
            ],
            TravelButton(
              'Done',
              key: const ValueKey('check_finish'),
              look: _later.isEmpty
                  ? TravelButtonLook.photo
                  : TravelButtonLook.honey,
              onTap: () => openTripDone(context, p.id, TripDone.packed),
            ),
          ],
        );
      }
      final r = all.elementAtOrNull(_at);
      void go({required bool done}) {
        AscentHaptics.lightImpact();
        if (done) {
          ref.read(tripCheckServiceProvider).tick(r!.id, done: true);
        } else {
          _later.add(r!);
        }
        setState(() => _at++);
      }

      return PhotoPage(
        photo: photo,
        children: r == null
            ? const []
            : [
                Semantics(
                  label: '${_at + 1} of ${all.length}',
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        for (var i = 0; i < all.length; i++)
                          Expanded(
                            child: Container(
                              height: 5,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: i <= _at
                                    ? TravelPalette.light.honey
                                    : TravelPalette.glassEdge,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(checkQuestion(r), style: onPhotoTitle(context, 38)),
                if (p.trip.people.where((x) => x.id == r.personId).firstOrNull
                    case final who?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      who.isMe ? 'Yours to do' : '${who.name} has this one',
                      style: onPhotoBody(context),
                    ),
                  ),
                const SizedBox(height: 22),
                TravelButtons([
                  TravelButton(
                    'Not yet',
                    key: const ValueKey('check_no'),
                    look: TravelButtonLook.honey,
                    onTap: () => go(done: false),
                  ),
                  TravelButton(
                    'Yes, done',
                    key: const ValueKey('check_yes'),
                    look: TravelButtonLook.photo,
                    onTap: () => go(done: true),
                  ),
                ]),
              ],
      );
    },
  );
}

/// "Power bank and charger" as a question someone would ask at the door.
@visibleForTesting
String checkQuestion(TripCheckRow r) => switch (r.key) {
  'id' => 'Is your ID in the bag?',
  'medicine' => '${r.title}?',
  'gas' => 'Gas, taps and switches off?',
  'windows' => 'Windows shut?',
  'milk' => 'Milk and paper stopped?',
  'keys' => 'Keys with a neighbour?',
  'charged' => 'Phone and power bank full?',
  'maps' => '${r.title}?',
  'told' => 'Does someone at home have your plan?',
  'alarm' => 'Alarm set?',
  final k? when k.startsWith('yes:') =>
    'Has ${r.title.replaceFirst(' has said yes', '')} said yes?',
  _ when r.phase == CheckPhase.bags.name => '${r.title}: packed?',
  _ => '${r.title}?',
};
