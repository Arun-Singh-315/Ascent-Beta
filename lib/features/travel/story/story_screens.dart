import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/travel_pics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/travel_story.dart';
import '../../../core/travel/booking_service.dart' show BookingView;
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_follow.dart';
import '../../../core/travel/trip_ready.dart' show CheckPhase;
import '../../../core/travel/trip_money.dart';
import '../../../core/travel/trip_share.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import '../journey/trip_done.dart';
import '../live/trail_map.dart';
import '../plan/plan_look.dart';
import '../travel_ui.dart';
import '../trip_builder.dart';
import '../visit_sheet.dart';

/// The lines kept for a trip's days, by day.
final dayLinesProvider = FutureProvider.family<Map<DateTime, String>, String>((
  ref,
  id,
) async {
  ref.watch(tripProvider(id));
  return {
    for (final d in await ref.watch(travelServiceProvider).dayLines(id))
      d.day: d.line,
  };
});

/// Medicine doses taken on the trip's days, of how many.
final _dosesProvider = FutureProvider.autoDispose.family<(int, int), String>((
  ref,
  id,
) async {
  final t = await ref.watch(tripProvider(id).future);
  return t == null ? (0, 0) : ref.watch(travelServiceProvider).doses(t.trip);
});

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// A photo of your own, filling its box.
class _Own extends StatelessWidget {
  const _Own(this.path);
  final String path;
  @override
  Widget build(BuildContext context) => Image.file(
    File(path),
    fit: BoxFit.cover,
    cacheWidth: 900,
    errorBuilder: (_, _, _) => ColoredBox(color: context.travel.wash),
  );
}

String _who(TripView t, String id) => id == t.me?.id ? 'You' : t.nameOf(id);

/// A trip's own best picture: yours first, then the place's, else hills.
class _Cover extends ConsumerWidget {
  const _Cover(this.id);
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(tripPhotosProvider(id)).value?.firstOrNull;
    if (mine != null) return _Own(mine.path);
    return PlacePhoto(
      ref.watch(tripPlanProvider(id)).value?.row.photo,
      full: true,
    );
  }
}

/// The report card: how it went in a sentence, what it cost, who owes whom,
/// what was done and missed, then each day with its photos.
class StoryScreen extends ConsumerStatefulWidget {
  const StoryScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends ConsumerState<StoryScreen> {
  bool _busy = false;

  Future<void> _pdf(
    TripView t,
    Map<DateTime, String> lines,
    List<VisitPhotoRow> photos,
    String verdict,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final url = ref.read(tripPlanProvider(t.id)).value?.row.photo;
    final cover = photos.isNotEmpty || url == null
        ? null
        : (await ref.read(travelPicsProvider)?.get(url))?.path;
    final files = ref.read(tripFilesProvider);
    final made = await files.pdf(
      '${t.trip.name} story',
      storyPdf(t, lines: lines, photos: photos, cover: cover, verdict: verdict),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (made == null) {
      AscentSnackBar.error(context, message: 'The PDF couldn’t be made.');
      return;
    }
    await files.send(made);
  }

  @override
  Widget build(BuildContext context) => TripBuilder(
    id: widget.id,
    builder: (context, t) {
      final c = context.travel;
      final photos = ref.watch(tripPhotosProvider(t.id)).value ?? const [];
      final plan = ref.watch(tripPlanProvider(t.id)).value;
      final path = ref.watch(tripPathProvider(t.id)).value ?? const [];
      final lines = ref.watch(dayLinesProvider(t.id)).value ?? const {};
      final s = tripStats(t, photos: photos.length);
      final stops = plan?.stops ?? const <TripStopRow>[];
      final doses = ref.watch(_dosesProvider(t.id)).value ?? const (0, 0);
      final checks = [
        for (final c in ref.watch(tripChecksProvider(t.id)).value ?? const [])
          if (CheckPhase.before.any((x) => x.name == c.phase)) c,
      ];
      final open = [
        for (final c in checks)
          if (c.doneAt == null) c.title,
      ];
      final missed = [
        for (final x in stops)
          if (x.day != null && !tripSaw(t, x)) x.name,
      ];
      final verdict = tripVerdict(t, stops: stops, doses: doses);
      final rides = [
        for (final b in plan?.bookings ?? const <BookingView>[])
          if (b.kind.moves && !b.cancelled) b,
      ];
      Widget head(String x) => Padding(
        padding: const EdgeInsets.only(top: 26, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(x, style: travelHead(context, size: 20)),
        ),
      );
      Widget line(String a, String b, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                a,
                style: strong ? travelStrong(context) : travelBody(context),
              ),
            ),
            const SizedBox(width: 12),
            Text(b, style: travelStrong(context)),
          ],
        ),
      );
      final days = {
        for (final v in t.visits) _d(v.at),
        for (final e in t.expenses)
          if (e.kind == 'expense') _d(e.at),
        ...lines.keys,
      }.toList()..sort();
      // Places you were, as stops already seen, in the order you went.
      final went = [
        for (final (i, v) in t.visits.indexed)
          if (v.lat != null && v.lon != null)
            TripStopRow(
              id: v.id,
              tripId: t.id,
              name: v.name,
              lat: v.lat,
              lon: v.lon,
              position: i,
              must: false,
              doneAt: v.at,
              createdAt: v.at,
              updatedAt: v.at,
            ),
      ];
      final shots = [
        for (final p in photos.take(3)) _Own(p.path),
        if (photos.isEmpty) ...[
          PlacePhoto(plan?.row.photo, full: true),
          for (final x
              in (plan?.stops ?? const <TripStopRow>[])
                  .where((x) => x.photo != null && x.photo != plan?.row.photo)
                  .take(2))
            PlacePhoto(x.photo, full: true),
        ],
      ];
      Widget round(Widget w) =>
          ClipRRect(borderRadius: BorderRadius.circular(24), child: w);
      return TravelPage(
        title: t.trip.name,
        lead: [
          ?tripDates(t.trip.startDay, t.trip.endDay),
          if (t.people.length > 1)
            'with ${t.people.where((p) => !p.isMe).map((p) => p.name).join(', ')}',
        ].join(', '),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TravelButtons([
              TravelButton(
                'Share',
                key: const ValueKey('summary_share'),
                icon: AppIcons.iosShare,
                look: TravelButtonLook.honey,
                onTap: () => showShareMenu(
                  context,
                  tripSummaryText(
                    t,
                    me: ref.read(myNameProvider).value ?? 'me',
                  ),
                  title: 'Share trip',
                ),
              ),
              TravelButton(
                'Keep as PDF',
                key: const ValueKey('story_pdf'),
                look: TravelButtonLook.honey,
                busy: _busy,
                onTap: () => _pdf(t, lines, photos, verdict),
              ),
            ]),
            const SizedBox(height: 8),
            TravelButton(
              'Done',
              key: const ValueKey('story_done'),
              onTap: () => t.ended
                  ? openTripDone(context, t.id, TripDone.closed)
                  : Navigator.of(context).maybePop(),
            ),
          ],
        ),
        children: [
          SizedBox(
            height: 248,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: round(shots.first)),
                if (shots.length > 1) ...[
                  const SizedBox(width: 7),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, x) in shots.skip(1).indexed) ...[
                          if (i > 0) const SizedBox(height: 7),
                          Expanded(child: round(x)),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (TrailMap.has(path, went)) ...[
            const SizedBox(height: 8),
            round(
              SizedBox(
                height: 170,
                child: TrailMap(path: path, stops: went),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            verdict,
            key: const ValueKey('report_verdict'),
            style: travelHead(context, size: 21).copyWith(height: 1.35),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 28,
            runSpacing: 10,
            children: [
              for (final (v, label) in [
                ('${s.days}', s.days == 1 ? 'day' : 'days'),
                ('${s.places}', s.places == 1 ? 'place' : 'places'),
                if (s.photos > 0)
                  ('${s.photos}', s.photos == 1 ? 'photo' : 'photos'),
                if (t.myShare > .5) (inr(t.myShare), 'your cost'),
              ])
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v, style: travelHead(context, size: 25)),
                    Text(label, style: travelSmall(context)),
                  ],
                ),
            ],
          ),
          if (t.total > 0) ...[
            head('What it cost'),
            if (t.trip.budget case final b?) line('Planned', inr(b)),
            line(
              t.people.length > 1 ? 'Spent together' : 'Spent',
              inr(t.total),
              strong: true,
            ),
            if (t.people.length > 1) line('Your own share', inr(t.myShare)),
            Divider(height: 18, color: c.line),
            for (final e
                in (t.byCategory.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value))))
              line(e.key.label, inr(e.value)),
          ],
          if (t.people.length > 1 && t.total > 0) ...[
            head('Who owes whom'),
            if (t.settlements.isEmpty)
              Text('Everyone is even.', style: travelBody(context))
            else
              TravelNote(
                key: const ValueKey('summary_settle'),
                tone: TravelTone.honey,
                onTap: () => context.open('/travel/plan/settle?id=${t.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final x in t.settlements)
                      line(
                        '${_who(t, x.from)} ${x.from == t.me?.id ? 'pay' : 'pays'} ${x.to == t.me?.id ? 'you' : _who(t, x.to)}',
                        inr(x.amount),
                        strong: true,
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Settle up',
                            style: travelStrong(context),
                          ),
                        ),
                        const TravelArrow(),
                      ],
                    ),
                  ],
                ),
              ),
          ],
          if (checks.isNotEmpty ||
              doses.$2 > 0 ||
              rides.isNotEmpty ||
              missed.isNotEmpty) ...[
            head('How it went'),
            if (missed.isNotEmpty)
              TravelRow(
                leading: const TravelIcon(
                  AppIcons.place,
                  tone: TravelTone.clay,
                ),
                title: 'Missed ${countOf(missed.length, 'place')}',
                sub: missed.join(', '),
              ),
            if (checks.isNotEmpty)
              TravelRow(
                leading: const TravelIcon(
                  AppIcons.checklist,
                  tone: TravelTone.leaf,
                ),
                title:
                    'Checklist, ${checks.length - open.length} of ${checks.length} done',
                sub: open.isEmpty
                    ? 'Nothing was left behind'
                    : 'Not ticked: ${open.take(4).join(', ')}${open.length > 4 ? ' and ${open.length - 4} more' : ''}',
              ),
            if (doses.$2 > 0)
              TravelRow(
                leading: const TravelIcon(
                  AppIcons.medication,
                  tone: TravelTone.leaf,
                ),
                title: 'Medicine, ${doses.$1} of ${doses.$2}',
                sub: doses.$1 == doses.$2
                    ? 'No dose missed'
                    : '${countOf(doses.$2 - doses.$1, 'dose')} missed',
              ),
            if (rides.isNotEmpty)
              TravelRow(
                leading: const TravelIcon(AppIcons.train, tone: TravelTone.sky),
                title: countOf(rides.length, 'journey'),
                sub: rides.map((b) => b.headline).join(', '),
              ),
          ],
          if (days.isNotEmpty) head('Day by day'),
          for (final (i, d) in days.indexed) ...[
            if (i > 0) const SizedBox(height: 18),
            Text(
              DateFormat('EEEE d MMMM').format(d),
              style: travelHead(context, size: 17.5),
            ),
            const SizedBox(height: 4),
            if (lines[d] case final x?)
              Text(x, style: travelBody(context).copyWith(color: c.ink)),
            if (dayStory(t, d) case final x?)
              Text(x, style: travelBody(context)),
          ],
          if (days.isEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'Places you save, photos and bills become the story here.',
              style: travelBody(context),
            ),
          ],
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: TravelChip(
              'All your trips',
              key: const ValueKey('story_passport'),
              icon: AppIcons.photoLibrary,
              onTap: () => context.open('/travel/plan/passport'),
            ),
          ),
        ],
      );
    },
  );
}

/// The end of a day: what happened, already written, and room for the one
/// thing worth remembering.
class NightScreen extends ConsumerStatefulWidget {
  const NightScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<NightScreen> createState() => _NightScreenState();
}

class _NightScreenState extends ConsumerState<NightScreen> {
  final _line = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TripBuilder(
    id: widget.id,
    builder: (context, t) {
      final now = DateTime.now();
      // After midnight it is still about the day that just ended.
      final day = _d(
        now.hour < 4 ? now.subtract(const Duration(days: 1)) : now,
      );
      final kept = ref.watch(dayLinesProvider(t.id)).value;
      if (kept != null && !_filled) {
        _filled = true;
        _line.text = kept[day] ?? '';
      }
      final seen = t.visits.where((v) => _d(v.at) == day).toList();
      final ids = {for (final v in seen) v.id};
      final photos = [
        for (final p in ref.watch(tripPhotosProvider(t.id)).value ?? const [])
          if (ids.contains(p.visitId)) p,
      ];
      final spent = t.expenses
          .where((e) => e.kind == 'expense' && _d(e.at) == day)
          .fold<double>(0, (a, e) => a + e.amount);
      return TravelPage(
        title: '${DateFormat('EEEE').format(day)}, written for you',
        footer: TravelButton(
          'Good night',
          key: const ValueKey('night_done'),
          onTap: () async {
            AscentHaptics.lightImpact();
            await ref
                .read(travelServiceProvider)
                .setDayLine(t.id, day, _line.text);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: SizedBox(
              height: 210,
              child: photos.isEmpty ? _Cover(t.id) : _Own(photos.first.path),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            dayStory(t, day) ??
                'Nothing was saved today. Some days are for doing nothing.',
            key: const ValueKey('night_story'),
            style: travelHead(context).copyWith(height: 1.5),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 28,
            runSpacing: 10,
            children: [
              for (final (v, label) in [
                if (seen.isNotEmpty)
                  ('${seen.length}', seen.length == 1 ? 'place' : 'places'),
                if (spent > .5) (inr(spent), 'spent'),
                if (photos.isNotEmpty)
                  ('${photos.length}', photos.length == 1 ? 'photo' : 'photos'),
              ])
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v, style: travelHead(context, size: 23)),
                    Text(label, style: travelSmall(context)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text('One thing to remember', style: travelSmall(context)),
          const SizedBox(height: 8),
          TravelField(
            key: const ValueKey('night_line'),
            controller: _line,
            hint: 'The tea on the forest road',
            onDone: () => FocusScope.of(context).unfocus(),
          ),
          if (seen.isNotEmpty) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TravelChip(
                'Add photos to ${seen.last.name}',
                key: const ValueKey('night_photos'),
                icon: AppIcons.photoLibrary,
                onTap: () => addVisitPhotos(context, ref, seen.last.id),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Every trip you've been on, as pictures.
class PassportScreen extends ConsumerWidget {
  const PassportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _d(DateTime.now());
    final been = [
      for (final t in ref.watch(tripsProvider).value ?? const <TripView>[])
        if (t.ended ||
            (t.trip.endDay != null && _d(t.trip.endDay!).isBefore(today)))
          t,
    ];
    final places = {
      for (final t in been)
        for (final v in t.visits) v.name.trim().toLowerCase(),
    }.length;
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    final wide =
        (MediaQuery.sizeOf(context).width - 40 - (big ? 0 : 10)) /
        (big ? 1 : 2);
    return TravelPage(
      title: 'Places that are yours',
      lead: been.isEmpty
          ? 'Your first finished trip will hang here.'
          : '${countOf(been.length, 'trip')}, ${countOf(places, 'place')}',
      footer: TravelButton(
        'Where to next?',
        key: const ValueKey('passport_next'),
        onTap: () => context.open('/travel/plan'),
      ),
      children: [
        if (been.isEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: const SizedBox(
              height: 260,
              child: PlacePhoto(null, full: true),
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final t in been)
              Semantics(
                button: true,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(26),
                  child: SizedBox(
                    width: wide,
                    height: 212,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Cover(t.id),
                        const PhotoShade(low: 1),
                        Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: ValueKey('passport_${t.id}'),
                            onTap: () =>
                                context.open('/travel/plan/story?id=${t.id}'),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.trip.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: onPhotoTitle(context, 22),
                                  ),
                                  Text(
                                    DateFormat('MMM y').format(
                                      t.trip.startDay ?? t.trip.createdAt,
                                    ),
                                    style: onPhotoSmall(context),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
