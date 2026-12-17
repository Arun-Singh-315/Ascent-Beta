import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart' show BookingView;
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/booking_words.dart';
import '../booking/travel_look.dart';
import '../plan/book_box.dart';
import '../plan/plan_look.dart';
import '../plan/plan_steps.dart';

/// Something to book, or booked: worked out from the plan and the tickets.
class _Book {
  const _Book(this.title, this.what, {this.booking, this.sub});
  final String title;
  final BookFor? what;
  final String? sub;
  final BookingView? booking;
  bool get done =>
      booking != null && booking!.status == BookingStatus.confirmed;
}

({List<_Book> way, List<_Book> stay}) _books(
  TripPlan p,
  Map<TripLeg, LegChoice> choices,
) {
  final (:there, :back) = ridesOf(p);
  // Going by what is already booked, else by the way chosen.
  final what = switch ((there ?? back)?.kind) {
    BookingKind.train => BookFor.train,
    BookingKind.flight => BookFor.fly,
    BookingKind.bus => BookFor.bus,
    _ => wayBook(p.way),
  };
  _Book ride(BookingView? b, String empty) {
    return b == null
        ? _Book(empty, what)
        : _Book(
            b.headline,
            null,
            booking: b,
            sub: b.status == BookingStatus.waiting
                ? 'Still on the waiting list'
                : bookingWhen(b),
          );
  }

  final room = p.bookings
      .where((b) => b.kind == BookingKind.stay && !b.cancelled)
      .firstOrNull;
  return (
    way: what == null && there == null && back == null
        ? const []
        : [
            if (there != null || choices[TripLeg.go] != LegChoice.own)
              ride(there, 'The way there'),
            if (back != null || choices[TripLeg.back] != LegChoice.own)
              ride(back, 'The way back'),
          ],
    stay: p.row.ownStay || p.dayCount < 2
        ? const []
        : [
            room == null
                ? _Book(
                    countOf(p.dayCount - 1, 'night'),
                    BookFor.stay,
                    sub: 'Nothing booked yet',
                  )
                : _Book(
                    room.headline,
                    null,
                    booking: room,
                    sub: bookingWhen(room),
                  ),
          ],
  );
}

/// How far along the trip is.
(int, int) _count(List<_Book> books, List<TripCheckRow> checks) {
  final before = checks.where(
    (c) => CheckPhase.before.any((x) => x.name == c.phase),
  );
  return (
    books.where((x) => x.done).length +
        before.where((c) => c.doneAt != null).length,
    books.length + before.length,
  );
}

/// The days before: one next step, then everything else folded away.
class ReadyScreen extends ConsumerStatefulWidget {
  const ReadyScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ReadyScreen> createState() => _ReadyScreenState();
}

class _ReadyScreenState extends ConsumerState<ReadyScreen> {
  /// Sections left open; closing one for another would make the list jump.
  final _open = <String>{};

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      final c = context.travel;
      final checks = ref.watch(tripChecksProvider(p.id)).value ?? const [];
      final b = _books(
        p,
        ref.watch(tripChoicesProvider(p.id)).value ?? const {},
      );
      final (done, all) = _count([...b.way, ...b.stay], checks);
      final waiting = b.way
          .where((x) => x.booking?.status == BookingStatus.waiting)
          .firstOrNull;
      final next = [...b.way, ...b.stay].where((x) => x.booking == null);
      final first = next.firstOrNull;
      final leave = leaveBy(p);
      List<TripCheckRow> of(CheckPhase x) =>
          checks.where((r) => r.phase == x.name).toList();
      final bags = of(CheckPhase.bags);
      final packed = bags.isNotEmpty && bags.every((r) => r.doneAt != null);
      return PhotoStep(
        photo: p.row.photo,
        actions: [
          if (all > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: StationBoard('$done of $all'),
            ),
        ],
        footer: TravelButtons([
          TravelButton(
            'Last check',
            key: const ValueKey('ready_check'),
            look: TravelButtonLook.honey,
            onTap: () => context.open('/travel/plan/check?id=${p.id}'),
          ),
          TravelButton(
            packed ? 'See the bag' : 'Pack the bags',
            key: const ValueKey('ready_pack'),
            onTap: () => context.open('/travel/plan/lists?id=${p.id}'),
          ),
        ]),
        children: [
          Text(_toGo(p.start), style: travelTitle(context)),
          const SizedBox(height: 14),
          if (waiting != null)
            _Waiting(p: p, booking: waiting.booking!)
          else if (first != null) ...[
            Text('Next', style: travelSmall(context)),
            Text(
              first.what == null
                  ? first.title
                  : first.what == BookFor.stay
                  ? 'A room for ${countOf(p.dayCount - 1, 'night')}'
                  : '${first.title}, before seats go',
              style: travelHead(context),
            ),
            const SizedBox(height: 10),
            if (first.what != null)
              BookBox(
                apps: appsFor(
                  p,
                  first.what!,
                  back: first.title.endsWith('back'),
                ),
                verb: first.what == BookFor.stay
                    ? 'Find a room'
                    : 'Find ${first.what == BookFor.train
                          ? 'trains'
                          : first.what == BookFor.fly
                          ? 'flights'
                          : 'buses'}',
                trip: p.id,
                what: first.what!,
              ),
          ] else
            TravelNote(
              tone: TravelTone.leaf,
              child: Text(
                done == all
                    ? 'Everything is done. Nothing left but to go.'
                    : 'Booked. Only small things left.',
              ),
            ),
          if (leave != null && leave.at.isAfter(DateTime.now())) ...[
            const SizedBox(height: 12),
            TravelRow(
              key: const ValueKey('ready_leave'),
              leading: const TravelIcon(AppIcons.taxi, tone: TravelTone.sky),
              title: 'Leave by ${clock(leave.at.hour * 60 + leave.at.minute)}',
              sub: planDay.format(leave.at),
              end: const TravelArrow(),
              onTap: () => context.open('/travel/plan/leave?id=${p.id}'),
            ),
          ],
          const SizedBox(height: 8),
          if (b.way.isNotEmpty) _bookGroup(context, p, 'Tickets', b.way),
          if (b.stay.isNotEmpty) _bookGroup(context, p, 'Stay', b.stay),
          for (final x in CheckPhase.before)
            if (of(x).isNotEmpty) _checkGroup(context, p, x, of(x)),
          _nudge(context, p),
          const SizedBox(height: 8),
          Text(
            'Lists come from your dates, weather and places.',
            style: travelSmall(context).copyWith(color: c.soft),
          ),
        ],
      );
    },
  );

  static String _toGo(DateTime start) {
    final now = DateTime.now();
    final n = DateTime.utc(
      start.year,
      start.month,
      start.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    return n > 1
        ? '$n days to go'
        : n == 1
        ? 'Tomorrow you go'
        : n == 0
        ? 'Today is the day'
        : 'You’re on your way';
  }

  Widget _group(
    BuildContext context,
    String name,
    int done,
    int all,
    List<Widget> Function() rows,
  ) {
    final c = context.travel;
    final open = _open.contains(name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: ValueKey('group_$name'),
            onTap: () {
              AscentHaptics.selectionClick();
              setState(() => open ? _open.remove(name) : _open.add(name));
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Row(
                children: [
                  Expanded(
                    child: Text(name, style: travelHead(context, size: 17.5)),
                  ),
                  Text(
                    done == all ? 'Done' : '$done of $all',
                    style: travelStrong(
                      context,
                    ).copyWith(color: done == all ? c.leafInk : c.soft),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) ...rows(),
        Divider(height: 1, color: c.line),
      ],
    );
  }

  Widget _bookGroup(
    BuildContext context,
    TripPlan p,
    String name,
    List<_Book> list,
  ) => _group(
    context,
    name,
    list.where((x) => x.done).length,
    list.length,
    () => [
      for (final x in list)
        TravelRow(
          line: false,
          leading: TravelTick(x.done),
          title: x.title,
          sub: x.sub ?? 'Nothing booked yet',
          end: const TravelArrow(),
          onTap: () => context.open(
            x.booking != null
                ? '/travel/booking?id=${x.booking!.id}'
                : x.what == BookFor.stay
                ? '/travel/plan/stay?id=${p.id}'
                : '/travel/plan/way?id=${p.id}',
          ),
        ),
    ],
  );

  Widget _checkGroup(
    BuildContext context,
    TripPlan p,
    CheckPhase x,
    List<TripCheckRow> list,
  ) => _group(
    context,
    x.label,
    list.where((r) => r.doneAt != null).length,
    list.length,
    () => [for (final r in list) CheckRow(row: r, people: p.trip.people)],
  );

  Widget _nudge(BuildContext context, TripPlan p) {
    final on = ref.watch(tripNudgeProvider(p.id)).value ?? false;
    final at = TripCheckService.nudgeAt(p);
    if (!at.isAfter(DateTime.now())) return const SizedBox.shrink();
    return Semantics(
      toggled: on,
      child: TravelRow(
        key: const ValueKey('ready_nudge'),
        line: false,
        leading: TravelIcon(
          AppIcons.notificationsActive,
          tone: on ? TravelTone.honey : TravelTone.leaf,
        ),
        title: 'Remind me the evening before',
        sub: '${planDay.format(at)}, ${clock(at.hour * 60 + at.minute)}',
        end: TravelTick(on),
        onTap: () async {
          AscentHaptics.selectionClick();
          final s = ref.read(tripCheckServiceProvider);
          await s.setNudge(p.id, on: !on);
          if (on) return;
          final rings = await ref.read(travelAskAlertsProvider)();
          if (!rings && context.mounted) {
            AscentSnackBar.show(
              context,
              message: 'Saved. Notifications are off, so it can’t ring yet.',
            );
          }
        },
      ),
    );
  }
}

/// A ticket still waiting: check it, or look at the other ways.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.p, required this.booking});
  final TripPlan p;
  final BookingView booking;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Next', style: travelSmall(context)),
      Text('Your ticket is still waiting', style: travelHead(context)),
      const SizedBox(height: 10),
      TravelButtons([
        TravelButton(
          'Other ways',
          look: TravelButtonLook.honey,
          onTap: () => context.open('/travel/plan/way?id=${p.id}'),
        ),
        TravelButton(
          'Check the ticket',
          key: const ValueKey('ready_waiting'),
          onTap: () => context.open('/travel/booking?id=${booking.id}'),
        ),
      ]),
    ],
  );
}

/// One thing on a list: tap to tick, tap the face to give it to someone.
class CheckRow extends ConsumerWidget {
  const CheckRow({super.key, required this.row, required this.people});
  final TripCheckRow row;
  final List<TripPersonRow> people;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.travel;
    final s = ref.read(tripCheckServiceProvider);
    final on = row.doneAt != null;
    final who = people.indexWhere((x) => x.id == row.personId);
    return Dismissible(
      key: ValueKey('check_${row.id}'),
      direction: DismissDirection.endToStart,
      background: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: AppSpace.s12),
          child: Text(
            'Leave out',
            style: travelSmall(context).copyWith(color: c.clay),
          ),
        ),
      ),
      onDismissed: (_) {
        s.remove(row.id);
        AscentSnackBar.undo(
          context,
          message: '${row.title} left out',
          onUndo: () => s.remove(row.id, undo: true),
        );
      },
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              checked: on,
              child: InkWell(
                key: ValueKey('tick_${row.key ?? row.title}'),
                onTap: () {
                  AscentHaptics.selectionClick();
                  s.tick(row.id, done: !on);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 54),
                  child: Row(
                    children: [
                      TravelTick(on),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            row.title,
                            style: travelBody(context).copyWith(
                              color: on ? c.soft : c.ink,
                              decoration: on
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (people.length > 1 && row.phase != CheckPhase.people.name)
            IconButton(
              key: ValueKey('give_${row.key ?? row.title}'),
              tooltip: who < 0
                  ? 'Give ${row.title} to someone'
                  : '${people[who].name} has ${row.title}',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              // Round the people on the trip, then back to nobody.
              onPressed: () {
                AscentHaptics.selectionClick();
                final n = who + 1;
                s.give(row.id, n >= people.length ? null : people[n].id);
              },
              icon: who < 0
                  ? Icon(AppIcons.personOutline, size: 21, color: c.soft)
                  : TravelFace(people[who].name, who, size: 32),
            ),
        ],
      ),
    );
  }
}
