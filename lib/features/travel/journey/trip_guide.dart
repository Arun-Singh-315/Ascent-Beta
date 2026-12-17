import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/schedule_picker.dart';
import '../booking/travel_look.dart';
import '../plan/plan_look.dart';
import '../plan/search_screen.dart' show PlaceBox;
import 'trip_journey.dart';
import 'trip_overview.dart';

/// Planning a trip one question at a time. Every answer shows what was
/// saved and what comes next; once they are all answered it becomes the
/// whole trip on one page, asks what else to remind about, and says goodbye
/// with what is done and what is still open.
class TripGuideScreen extends ConsumerStatefulWidget {
  const TripGuideScreen({
    super.key,
    required this.id,
    this.saved,
    this.all = false,
  });
  final String id;

  /// The step that brought you here.
  final TripStep? saved;

  /// Straight to the whole trip, whatever is still open.
  final bool all;

  @override
  ConsumerState<TripGuideScreen> createState() => _TripGuideScreenState();
}

/// The questions, then the summary.
const _asked = [TripStep.where, TripStep.way, TripStep.stay, TripStep.see];

class _TripGuideScreenState extends ConsumerState<TripGuideScreen> {
  late TripStep? _saved = widget.saved;
  bool _left = false, _finishing = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    ref.read(tripCheckServiceProvider).setReminders(widget.id).ignore();
  }

  static bool _asking(TripJourney j) =>
      !j.again &&
      const [
        TripNeed.dates,
        TripNeed.places,
        TripNeed.go,
        TripNeed.back,
        TripNeed.stay,
      ].contains(j.need);

  /// Whatever an answer changed is what was just saved.
  void _changed(TripJourney? old, TripJourney? now) {
    if (old == null || now == null) return;
    final here = ModalRoute.of(context)?.isCurrent ?? true;
    for (final s in _asked) {
      // Places also arrive on their own; only a visit to them is an answer.
      if (s == TripStep.see && here) continue;
      final a = old.step(s), b = now.step(s);
      if (a.state != b.state && b.state == StepMark.done ||
          a.lines.join() != b.lines.join()) {
        setState(() => _saved = s);
        // What was saved and the next question are at the top.
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    }
  }

  Future<void> _finish(TripJourney j) async {
    if (_finishing) return;
    _finishing = true;
    // Reminders are no use if the phone may not show them.
    final rings = await ref.read(travelAskAlertsProvider)();
    if (!mounted) return;
    final reminders = ref.read(tripRemindersProvider(widget.id)).value;
    final done = await showDialog<bool>(
      context: context,
      builder: (_) =>
          TripReadyDialog(j, reminders: reminders ?? const [], rings: rings),
    );
    _finishing = false;
    if (done != true || !mounted) return;
    setState(() => _left = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<TripJourney?>(tripJourneyProvider(widget.id), _changed);
    // Kept alive, so the goodbye can read them.
    ref.watch(tripRemindersProvider(widget.id));
    final j = ref.watch(tripJourneyProvider(widget.id));
    if (j == null) return const TravelPage(children: []);
    if (_asking(j) && !widget.all) return _question(context, j);
    final ahead =
        !const [TripNeed.live, TripNeed.end].contains(j.need) && !j.trip.ended;
    return PopScope(
      canPop: _left || widget.all || !ahead,
      onPopInvokedWithResult: (went, _) {
        if (!went) _finish(j);
      },
      child: _WholeTrip(
        j,
        saved: _saved,
        onDone: ahead ? () => _finish(j) : null,
      ),
    );
  }

  Widget _question(BuildContext context, TripJourney j) {
    final now = switch (j.need) {
      TripNeed.dates => TripStep.where,
      TripNeed.places => TripStep.see,
      TripNeed.stay => TripStep.stay,
      _ => TripStep.way,
    };
    final at = _asked.indexOf(now);
    return TravelPage(
      controller: _scroll,
      title: j.trip.trip.name,
      lead: 'Step ${at + 1} of ${_asked.length + 1}: ${now.title}',
      children: [
        _Dots(j, at: at),
        const SizedBox(height: AppSpace.s16),
        if (_saved case final s?) ...[
          _Saved(j.step(s)),
          const SizedBox(height: AppSpace.s12),
        ],
        TripNextCard(j, guided: true),
        const SizedBox(height: AppSpace.s24),
        Text('Your trip so far', style: travelHead(context, size: 20)),
        const SizedBox(height: 4),
        TripPath(j, upTo: TripStep.see),
        const SizedBox(height: AppSpace.s8),
        Text(
          'You can stop any time. Everything above is saved.',
          style: travelSmall(context),
        ),
      ],
    );
  }
}

/// Where you are in the questions: done, now and to come.
class _Dots extends StatelessWidget {
  const _Dots(this.journey, {required this.at});
  final TripJourney journey;
  final int at;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i <= _asked.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 6,
                decoration: BoxDecoration(
                  color: i == at
                      ? p.honey
                      : i < _asked.length &&
                            journey.step(_asked[i]).state == StepMark.done
                      ? p.leaf
                      : p.line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Saved extends StatelessWidget {
  const _Saved(this.step);
  final JourneyStep step;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: TravelNote(
      key: const ValueKey('guide_saved'),
      tone: TravelTone.leaf,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TravelTick(true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Saved: ${step.step.title}', style: travelStrong(context)),
                for (final l in step.lines)
                  Text(
                    l,
                    style: travelSmall(
                      context,
                    ).copyWith(color: context.travel.leafInk),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// ── Everything on one page ────────────────────────────────────────────────

class _WholeTrip extends ConsumerWidget {
  const _WholeTrip(this.journey, {required this.saved, required this.onDone});
  final TripJourney journey;
  final TripStep? saved;

  /// Null once the trip has begun: then it is only read.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = journey, t = j.trip, p = j.plan, id = t.id;
    final checks = ref.watch(tripChecksProvider(id)).value ?? const [];
    Widget head(String s) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s24, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(s, style: travelHead(context, size: 20)),
      ),
    );
    return TravelPage(
      footer: TravelButtons([
        if (p != null)
          TravelButton(
            'Share',
            key: const ValueKey('whole_share'),
            icon: AppIcons.iosShare,
            look: TravelButtonLook.honey,
            onTap: () => context.open('/travel/plan/share?id=$id'),
          ),
        TravelButton(
          onDone == null ? 'Back' : 'All done',
          key: const ValueKey('whole_done'),
          onTap: onDone ?? () => Navigator.of(context).maybePop(),
        ),
      ]),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            height: 150,
            child: PlacePhoto(p?.row.photo, full: true),
          ),
        ),
        const SizedBox(height: 14),
        Text('Your whole trip', style: travelSmall(context)),
        Semantics(
          header: true,
          child: Text(t.trip.name, style: travelTitle(context)),
        ),
        const SizedBox(height: 4),
        Text(
          j.step(TripStep.where).lines.join(' · '),
          style: travelBody(context),
        ),
        if (saved case final s?) ...[
          const SizedBox(height: 14),
          _Saved(j.step(s)),
        ],
        const SizedBox(height: 8),
        TripPath(j, upTo: TripStep.see),
        if (p != null && TripDays.has(j)) ...[
          head('Day by day'),
          for (final (i, d) in p.days.indexed) _Day(plan: p, index: i, day: d),
        ],
        if (checks.isNotEmpty) ...[
          head('Checklist'),
          for (final x in CheckPhase.before)
            if (checks.any((c) => c.phase == x.name))
              _Group(id, x, [
                for (final c in checks)
                  if (c.phase == x.name) c,
              ]),
        ],
        head('Money'),
        TripMoneyRow(t),
        if (onDone != null && p != null) ...[
          head('I’ll remind you'),
          TripReminders(p),
        ],
      ],
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({required this.plan, required this.index, required this.day});
  final TripPlan plan;
  final int index;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final rows = tripDayRows(plan, day);
    return InkWell(
      key: ValueKey('whole_day_$index'),
      onTap: () => context.open('/travel/plan/days?id=${plan.id}&day=$index'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                'Day ${index + 1}, ${planDay.format(day)}',
                ?tripDayWeather(plan, day),
              ].join('  ·  '),
              style: travelSmall(
                context,
              ).copyWith(color: context.travel.leafInk),
            ),
            const SizedBox(height: 2),
            if (rows.isEmpty) Text('A free day', style: travelStrong(context)),
            for (final (at, name, _) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (at > 0 && at < 24 * 60)
                        TextSpan(
                          text: '${clock(at)}  ',
                          style: travelSmall(context),
                        ),
                      TextSpan(text: name),
                    ],
                  ),
                  style: travelStrong(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One list in a line: how much is done, and what is still open.
class _Group extends StatelessWidget {
  const _Group(this.trip, this.phase, this.rows);
  final String trip;
  final CheckPhase phase;
  final List<TripCheckRow> rows;

  @override
  Widget build(BuildContext context) {
    final open = [
      for (final r in rows)
        if (r.doneAt == null) r.title,
    ];
    return TravelRow(
      leading: TravelTick(open.isEmpty),
      title: '${phase.label}, ${rows.length - open.length} of ${rows.length}',
      sub: open.isEmpty ? 'All done' : open.join(', '),
      end: const TravelArrow(),
      onTap: () => context.open('/travel/plan/ready?id=$trip'),
    );
  }
}

// ── Reminders ─────────────────────────────────────────────────────────────

enum _When {
  early('3 days before', -3, 18),
  before('The day before', -1, 18),
  morning('That morning', 0, 7);

  const _When(this.label, this.days, this.hour);
  final String label;
  final int days, hour;
}

/// What this trip will remind about, each on or off, and room for more.
/// They show in Things on their day.
class TripReminders extends ConsumerStatefulWidget {
  const TripReminders(this.plan, {super.key});
  final TripPlan plan;
  @override
  ConsumerState<TripReminders> createState() => _TripRemindersState();
}

class _TripRemindersState extends ConsumerState<TripReminders> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  static String _at(DateTime d) =>
      '${planDay.format(d)}, ${clock(d.hour * 60 + d.minute)}';

  DateTime _on(_When w) {
    final s = widget.plan.start;
    return DateTime(s.year, s.month, s.day + w.days, w.hour);
  }

  Future<void> _add(String what, {DateTime? at}) async {
    if (what.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final open = [
      for (final w in _When.values)
        if (_on(w).isAfter(now)) w,
    ];
    // Asked for in words, so nobody has to think in dates.
    final pick = await showDialog<Object>(
      context: context,
      builder: (context) => _Ask(
        title: 'When should I remind you?',
        sub: what.trim(),
        children: [
          for (final w in open)
            TravelRow(
              key: ValueKey('when_${w.name}'),
              title: w.label,
              sub: _at(_on(w)),
              end: const TravelArrow(),
              onTap: () => Navigator.of(context).pop(w),
            ),
          TravelRow(
            key: const ValueKey('when_pick'),
            line: false,
            title: 'Another time',
            sub: 'Pick the day and time',
            end: const TravelArrow(),
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final when = pick is _When
        ? _on(pick)
        : await pickFutureSchedule(context, purpose: 'Reminder');
    if (when == null || !mounted) return;
    final ok = await ref
        .read(tripCheckServiceProvider)
        .remindMe(widget.plan.id, what, when);
    if (!mounted) return;
    if (ok) {
      AscentHaptics.lightImpact();
      _text.clear();
    } else {
      AscentSnackBar.show(context, message: 'That time has passed already.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.plan;
    final s = ref.read(tripCheckServiceProvider);
    final list = ref.watch(tripRemindersProvider(p.id)).value ?? const [];
    final last = ref.watch(tripNudgeProvider(p.id)).value ?? false;
    final eve = TripCheckService.nudgeAt(p);
    Widget row(
      String key,
      String title,
      String sub,
      bool on,
      Future<bool> Function() flip,
    ) => Semantics(
      toggled: on,
      child: TravelRow(
        key: ValueKey(key),
        leading: TravelIcon(
          AppIcons.notificationsActive,
          tone: on ? TravelTone.honey : TravelTone.leaf,
        ),
        title: title,
        sub: sub,
        end: TravelTick(on),
        onTap: () async {
          AscentHaptics.selectionClick();
          final ok = await flip();
          if (!ok && !on && context.mounted) {
            AscentSnackBar.show(
              context,
              message: 'That time has passed already.',
            );
          }
        },
      ),
    );
    final titles = {for (final r in list) r.title};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'These show in Things on their day. Tap one to switch it off.',
          style: travelSmall(context),
        ),
        for (final (i, r) in list.indexed)
          row(
            'remind_$i',
            r.title,
            r.at == null ? 'Off' : _at(r.at!),
            r.at != null,
            () => s.switchReminder(r.id, on: r.at == null),
          ),
        if (eve.isAfter(DateTime.now()))
          row(
            'remind_last',
            'Last check of bags and papers',
            last ? _at(eve) : 'Off',
            last,
            () => s.setNudge(p.id, on: !last),
          ),
        const SizedBox(height: AppSpace.s20),
        Text(
          'Anything else to remind you about?',
          style: travelHead(context, size: 18),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final x in const [
              'Charge the camera',
              'Pay bills before I go',
              'Tell the neighbours',
              'Buy snacks for the way',
            ])
              if (!titles.contains(x))
                TravelChip(x, icon: AppIcons.add, onTap: () => _add(x)),
          ],
        ),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: context.travel.line),
            borderRadius: BorderRadius.circular(33),
          ),
          child: PlaceBox(
            onGo: () => _add(_text.text),
            child: TextField(
              key: const ValueKey('remind_text'),
              controller: _text,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: _add,
              cursorColor: context.travel.leafInk,
              style: travelStrong(context).copyWith(fontSize: 16),
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                hintText: 'Type anything',
                hintStyle: travelBody(context).copyWith(fontSize: 16),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A small card in the middle of the screen with a question and answers.
class _Ask extends StatelessWidget {
  const _Ask({required this.title, required this.sub, required this.children});
  final String title, sub;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _Popup(
    child: Padding(
      padding: const EdgeInsets.all(AppSpace.s20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: travelHead(context, size: 20)),
          Text(sub, style: travelSmall(context)),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

class _Popup extends StatelessWidget {
  const _Popup({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: context.travel.page,
    surfaceTintColor: context.travel.page,
    insetPadding: const EdgeInsets.all(AppSpace.s20),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: SingleChildScrollView(child: child),
    ),
  );
}

// ── Before you go ─────────────────────────────────────────────────────────

/// The goodbye: what is done, what is still open, and when Ascent will
/// speak up next.
class TripReadyDialog extends StatelessWidget {
  const TripReadyDialog(
    this.journey, {
    super.key,
    required this.reminders,
    required this.rings,
  });
  final TripJourney journey;
  final List<TripReminder> reminders;
  final bool rings;

  @override
  Widget build(BuildContext context) {
    final j = journey, name = j.trip.trip.name, p = context.travel;
    final open = [
      for (final s in _asked)
        if (j.step(s).state != StepMark.done) j.step(s),
    ];
    final (ticked, all) = j.ready;
    final next = reminders.where((r) => r.at != null).toList();
    Widget line(bool done, String title, String sub) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          done
              ? const TravelTick(true)
              : Icon(AppIcons.alarm, size: 26, color: p.clay),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: travelStrong(context)),
                Text(sub, style: travelSmall(context)),
              ],
            ),
          ),
        ],
      ),
    );
    return _Popup(
      key: const ValueKey('trip_ready'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 130,
            child: PlacePhoto(j.plan?.row.photo, full: true),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpace.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  open.isEmpty ? '$name is all set' : '$name is saved',
                  style: travelTitle(context).copyWith(fontSize: 25),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    tripWhen(j.trip, DateTime.now()),
                    open.isEmpty
                        ? 'every step is done'
                        : '${countOf(open.length, 'thing')} still open',
                  ].join(', '),
                  style: travelBody(context),
                ),
                const SizedBox(height: 16),
                for (final s in _asked)
                  line(
                    j.step(s).state == StepMark.done,
                    s.title,
                    // Never asked or put off: say so, not what it is about.
                    j.step(s).state == StepMark.ahead ||
                            j.step(s).state == StepMark.now && !j.again
                        ? 'Not decided yet'
                        : j.step(s).lines.join('\n'),
                  ),
                if (all > 0)
                  line(
                    ticked == all,
                    'Checklist, $ticked of $all',
                    ticked == all
                        ? 'Everything is packed'
                        : 'We go through it the evening before',
                  ),
                if (next.isNotEmpty)
                  line(
                    rings,
                    countOf(next.length, 'reminder'),
                    rings
                        ? 'First: ${next.first.title}, ${planDay.format(next.first.at!)}'
                        : 'Notifications are off, so they can’t ring yet',
                  ),
                const SizedBox(height: 4),
                TravelButton(
                  'Done',
                  key: const ValueKey('ready_done'),
                  onTap: () => Navigator.of(context).pop(true),
                ),
                const SizedBox(height: 8),
                TravelButton(
                  'Change something',
                  key: const ValueKey('ready_change'),
                  look: TravelButtonLook.plain,
                  onTap: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
