import 'dart:io';

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/travel/here_locator.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_split.dart';
import '../../core/utils/human_time.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_press_feedback.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/icon_tile.dart';
import '../../shared/widgets/thought_format_bar.dart';
import '../../shared/widgets/thought_rich_text.dart';
import 'bill_sheet.dart';
import '../../shared/share/share_out.dart';
import 'place_share.dart';
import 'travel_ui.dart';

/// "I'm here": the place is saved at once and its story opens; the phone's
/// location, place name and weather fill in while you look (never a wait).
Future<void> showHereSheet(BuildContext context) {
  HapticFeedback.selectionClick();
  return _open(context, const PlaceStory(locate: true));
}

/// Adds a place by name, without reading the location.
Future<void> showAddPlaceSheet(BuildContext context, {String? tripId}) =>
    _open(context, PlaceStory(manual: true, tripId: tripId));

/// Opens a saved place as its story.
Future<void> showVisitSheet(BuildContext context, String visitId) =>
    _open(context, PlaceStory(visitId: visitId));

Future<void> _open(BuildContext context, Widget story) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => story));

/// Picks photos and attaches them to [visitId].
Future<void> addVisitPhotos(
  BuildContext context,
  WidgetRef ref,
  String visitId,
) async {
  try {
    final paths = await pickVisitPhotos();
    if (paths.isEmpty) return;
    await ref.read(travelServiceProvider).addPhotos(visitId, paths);
    if (context.mounted) {
      AscentSnackBar.success(
        context,
        message: paths.length == 1
            ? '1 photo added'
            : '${paths.length} photos added',
      );
    }
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(
        context,
        message: "Couldn't open your photos. Check photo access in Settings.",
      );
    }
  }
}

/// Kinds of place, for the "Change kind" picker.
const _kinds = <(String?, String)>[
  ('food', 'Food'),
  ('stay', 'Stay'),
  ('sight', 'Sight'),
  ('nature', 'Nature'),
  ('shop', 'Shopping'),
  ('transit', 'Transit'),
  (null, 'Other'),
];

/// A place on one scrolling page: the place, your note, photos, the money
/// spent there and who was there.
class PlaceStory extends ConsumerStatefulWidget {
  const PlaceStory({
    super.key,
    this.visitId,
    this.locate = false,
    this.manual = false,
    this.tripId,
  });

  /// An existing place; null creates one.
  final String? visitId;

  /// Save at once and fill in the location in the background.
  final bool locate;

  /// Ask for the name first (no location).
  final bool manual;

  /// The trip for a new place (defaults to the live trip).
  final String? tripId;

  @override
  ConsumerState<PlaceStory> createState() => _PlaceStoryState();
}

class _PlaceStoryState extends ConsumerState<PlaceStory> {
  String? _id;
  bool _locating = false;
  HereProblem? _problem;
  List<PlaceGuess> _guesses = const [];
  final _manual = TextEditingController();

  @override
  void initState() {
    super.initState();
    _id = widget.visitId;
    if (_id == null && widget.locate) _startHere();
  }

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  /// Saves the place now, then asks the phone where it is.
  Future<void> _startHere() async {
    _locating = true;
    final travel = ref.read(travelServiceProvider);
    final id = await travel.addVisit(name: 'New place', named: false);
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() => _id = id);
    final here = await ref.read(hereLocatorProvider).locate();
    if (here.found) {
      await travel.nameVisit(
        id,
        fix: here.fix,
        guesses: here.guesses,
        weather: here.weather,
      );
    }
    if (!mounted) return;
    setState(() {
      _locating = false;
      _problem = here.found ? null : here.problem;
      _guesses = here.guesses;
    });
  }

  Future<void> _saveManual() async {
    final name = _manual.text.trim();
    if (name.isEmpty) return;
    final id = await ref
        .read(travelServiceProvider)
        .addVisit(
          name: name,
          tripId: widget.tripId == null
              ? const Value.absent()
              : Value(widget.tripId),
        );
    HapticFeedback.lightImpact();
    if (mounted) setState(() => _id = id);
  }

  /// Writes or edits the note in a sheet, so the page never jumps around.
  Future<void> _editNote(VisitRow v) async {
    final text = await showAscentSheet<String>(
      context: context,
      builder: (_) => _NotePanel(initial: v.note ?? ''),
    );
    if (text == null) return;
    await ref
        .read(travelServiceProvider)
        .editVisit(v.id, note: Value(text.trim()));
    HapticFeedback.lightImpact();
  }

  Future<void> _more(VisitRow v) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: v.name,
      actions: const [
        AscentAction('rename', 'Rename', AppIcons.edit),
        AscentAction('kind', 'Change kind', AppIcons.labelOutline),
        AscentAction(
          'delete',
          'Delete this place',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'rename':
        await _rename(v);
      case 'kind':
        await _changeKind(v);
      case 'delete':
        await _delete(v);
    }
  }

  Future<void> _rename(VisitRow v) async {
    final name = await showAscentSheet<String>(
      context: context,
      builder: (_) => _RenamePanel(initial: v.named ? v.name : ''),
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(travelServiceProvider).editVisit(v.id, name: name);
  }

  Future<void> _changeKind(VisitRow v) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'What kind of place?',
      actions: [
        for (final (k, label) in _kinds)
          AscentAction(k ?? 'other', label, visitIcon(k)),
      ],
    );
    if (pick == null) return;
    await ref
        .read(travelServiceProvider)
        .editVisit(v.id, kind: Value(pick == 'other' ? null : pick));
  }

  Future<void> _delete(VisitRow v) async {
    final travel = ref.read(travelServiceProvider);
    final at = await travel.deleteVisit(v.id);
    if (!mounted) return;
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    if (root.mounted) {
      AscentSnackBar.undo(
        root,
        message: 'Place deleted',
        onUndo: () => travel.restoreVisit(v.id, at),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (_id == null) {
      return Scaffold(
        backgroundColor: t.canvas,
        body: SafeArea(
          child: widget.manual
              ? _Manual(controller: _manual, onSave: _saveManual)
              : const Center(child: CupertinoActivityIndicator(radius: 14)),
        ),
      );
    }
    final visit = ref.watch(visitProvider(_id!)).value;
    if (visit == null) {
      return Scaffold(
        backgroundColor: t.canvas,
        body: const Center(child: CupertinoActivityIndicator(radius: 14)),
      );
    }
    final trip = visit.tripId == null
        ? null
        : ref.watch(tripProvider(visit.tripId!)).value;
    final photos = ref.watch(visitPhotosProvider(visit.id)).value ?? const [];
    final bills = ref.watch(visitBillsProvider(visit.id)).value ?? const [];
    final note = (visit.note ?? '').trim();
    final total = bills.fold<double>(0, (s, b) => s + b.amount);

    // One calm page that fits: the place up top, three even actions, then
    // only the things you've added (note, photos, bills) and who was there.
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  AscentButton.icon(
                    key: const ValueKey('place_close'),
                    icon: AppIcons.arrowBack,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  AscentButton.icon(
                    key: const ValueKey('place_share'),
                    icon: AppIcons.iosShare,
                    tooltip: 'Share this place',
                    onPressed: () => showShareMenu(
                      context,
                      placeShareText(visit),
                      title: 'Share this place',
                      subject: visit.name,
                    ),
                  ),
                  AscentButton.icon(
                    key: const ValueKey('place_more'),
                    icon: AppIcons.moreHoriz,
                    tooltip: 'Rename, change kind, delete',
                    onPressed: () => _more(visit),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                key: const ValueKey('place_page'),
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s4,
                  AppSpace.s16,
                  AppSpace.s32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  _PlaceHero(
                    visit: visit,
                    trip: trip,
                    locating: _locating,
                    problem: _problem,
                    guesses: _guesses,
                    onRename: () => _rename(visit),
                  ),
                  const SizedBox(height: AppSpace.s12),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionTile(
                          key: const ValueKey('visit_add_note'),
                          icon: AppIcons.editNote,
                          label: 'Note',
                          status: note.isEmpty ? 'Add' : 'Edit',
                          onTap: () => _editNote(visit),
                        ),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: _ActionTile(
                          key: const ValueKey('visit_add_photos'),
                          icon: AppIcons.photoLibrary,
                          label: 'Photos',
                          status: photos.isEmpty ? 'Add' : '${photos.length}',
                          onTap: () => addVisitPhotos(context, ref, visit.id),
                        ),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: _ActionTile(
                          key: const ValueKey('visit_add_bill'),
                          icon: AppIcons.receiptLong,
                          label: 'Bill',
                          status: bills.isEmpty ? 'Add' : rupees(total),
                          onTap: () => showBillSheet(
                            context,
                            tripId: visit.tripId,
                            visitId: visit.id,
                            title: visit.name,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s12),
                    _NoteCard(note: note, onEdit: () => _editNote(visit)),
                  ],
                  if (photos.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s12),
                    _PhotosCard(visit: visit, photos: photos),
                  ],
                  if (bills.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s12),
                    _MoneyCard(visit: visit, trip: trip, bills: bills),
                  ],
                  if (trip != null) ...[
                    const SizedBox(height: AppSpace.s12),
                    _PeopleCard(visit: visit, trip: trip),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A story card: a short heading, an optional trailing count or button,
/// then its content. One look for every section on the page.
class _StoryCard extends StatelessWidget {
  const _StoryCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });
  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AscentTextStyles.label.copyWith(
                    color: t.label,
                    fontSize: 17,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: AppSpace.s12),
          child,
        ],
      ),
    );
  }
}

/// One of the three even actions under the place: icon, name, and what's
/// there now ("Add", "3", "₹5,100").
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.status,
    required this.onTap,
  });
  final IconData icon;
  final String label, status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final empty = status == 'Add';
    return Semantics(
      button: true,
      label: '$label, $status',
      child: AscentPressFeedback(
        child: AscentCard.solid(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpace.s16,
            horizontal: AppSpace.s8,
          ),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.actionTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 22, color: t.action),
              ),
              const SizedBox(height: AppSpace.s8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
              const SizedBox(height: 2),
              Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: empty ? t.action : t.labelSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The place itself, centred: its kind, name, when and where, and the
/// weather and trip as small pills.
class _PlaceHero extends ConsumerWidget {
  const _PlaceHero({
    required this.visit,
    required this.trip,
    required this.locating,
    required this.problem,
    required this.guesses,
    required this.onRename,
  });
  final VisitRow visit;
  final TripView? trip;
  final bool locating;
  final HereProblem? problem;
  final List<PlaceGuess> guesses;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final tint = KindTints.of(visit.kind, dark: context.glass.isDark);
    final when = humanWhen(visit.at);
    final others = guesses.where((x) => x.name != visit.name).toList();
    final problemText = switch (problem) {
      null => null,
      HereProblem.permissionDenied =>
        'Location is off for Ascent. Name the place yourself.',
      HereProblem.locationOff =>
        'Your phone’s location is off. Name the place yourself.',
      _ => 'No location fix. Name the place yourself.',
    };
    final line = [
      if (when.isNotEmpty) when[0].toUpperCase() + when.substring(1),
      ?visit.area,
    ].join(' · ');
    Widget pill(IconData icon, String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: t.recessed,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: t.labelSecondary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ),
        ],
      ),
    );
    return AscentCard.solid(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s24,
        AppSpace.s20,
        AppSpace.s20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(icon: visitIcon(visit.kind), tint: tint, size: 64),
          const SizedBox(height: AppSpace.s12),
          Text(
            visit.named
                ? visit.name
                : (locating ? 'Finding this place…' : 'New place'),
            key: const ValueKey('visit_name'),
            textAlign: TextAlign.center,
            style: AscentTextStyles.greeting.copyWith(
              color: t.label,
              fontSize: 26,
            ),
          ),
          if (line.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s4),
            Text(
              line,
              textAlign: TextAlign.center,
              style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
            ),
          ],
          if (locating) ...[
            const SizedBox(height: AppSpace.s8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CupertinoActivityIndicator(radius: 8),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Saved. Adding the name and weather…',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (visit.weather != null || trip != null) ...[
            const SizedBox(height: AppSpace.s12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                if (visit.weather != null)
                  pill(AppIcons.wbSunny, visit.weather!),
                if (trip != null)
                  pill(AppIcons.luggage, '${trip!.trip.name} trip'),
              ],
            ),
          ],
          if (!visit.named && !locating) ...[
            if (problemText != null) ...[
              const SizedBox(height: AppSpace.s12),
              Text(
                problemText,
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(color: t.warning),
              ),
            ],
            const SizedBox(height: AppSpace.s16),
            AscentButton.primary(
              key: const ValueKey('place_name_it'),
              label: 'Name this place',
              icon: AppIcons.edit,
              compact: true,
              onPressed: onRename,
            ),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s16),
            Divider(height: 1, color: t.separator),
            const SizedBox(height: AppSpace.s12),
            Text(
              'Not the right place?',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: AppSpace.s8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                for (final o in others.take(4))
                  AppChip(
                    key: ValueKey('visit_guess_${o.name}'),
                    label: o.name,
                    icon: visitIcon(o.kind),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ref
                          .read(travelServiceProvider)
                          .editVisit(
                            visit.id,
                            name: o.name,
                            area: Value(o.area),
                            kind: Value(o.kind),
                          );
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note, required this.onEdit});
  final String note;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _StoryCard(
      key: const ValueKey('place_card_note'),
      title: 'Note',
      trailing: AscentSmallButton.ghost(
        key: const ValueKey('visit_edit_note'),
        label: 'Edit',
        onPressed: onEdit,
      ),
      child: ThoughtRichText(
        note,
        key: const ValueKey('visit_note_text'),
        style: AscentTextStyles.body.copyWith(
          color: t.label,
          fontSize: 17,
          height: 1.45,
        ),
      ),
    );
  }
}

class _PhotosCard extends ConsumerWidget {
  const _PhotosCard({required this.visit, required this.photos});
  final VisitRow visit;
  final List<VisitPhotoRow> photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    Widget thumb(VisitPhotoRow p) => GestureDetector(
      key: ValueKey('visit_photo_${p.id}'),
      onTap: () => _viewPhoto(context, ref, p),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 1,
          child: Image.file(
            File(p.path),
            fit: BoxFit.cover,
            cacheWidth: 400,
            errorBuilder: (_, _, _) => Container(
              color: t.recessed,
              child: Icon(AppIcons.brokenImage, color: t.labelTertiary),
            ),
          ),
        ),
      ),
    );
    return _StoryCard(
      key: const ValueKey('place_card_photos'),
      title: photos.length == 1 ? '1 photo' : '${photos.length} photos',
      trailing: AscentSmallButton.ghost(
        key: const ValueKey('visit_pick_photos'),
        label: 'Add',
        glyph: AscentGlyph.plus,
        onPressed: () => addVisitPhotos(context, ref, visit.id),
      ),
      child: GridView.count(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        children: [for (final p in photos) thumb(p)],
      ),
    );
  }

  Future<void> _viewPhoto(
    BuildContext context,
    WidgetRef ref,
    VisitPhotoRow p,
  ) async {
    final remove = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    child: Center(child: Image.file(File(p.path))),
                  ),
                ),
                Positioned(
                  left: 8,
                  top: 4,
                  child: AscentButton.icon(
                    icon: AppIcons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(ctx).pop(false),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: AscentButton.destructive(
                    key: const ValueKey('photo_remove'),
                    label: 'Remove photo',
                    onPressed: () => Navigator.of(ctx).pop(true),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (remove == true) {
      await ref.read(travelServiceProvider).removePhoto(p.id);
      if (context.mounted) {
        AscentSnackBar.show(context, message: 'Photo removed');
      }
    }
  }
}

class _MoneyCard extends StatelessWidget {
  const _MoneyCard({
    required this.visit,
    required this.trip,
    required this.bills,
  });
  final VisitRow visit;
  final TripView? trip;
  final List<TripExpenseRow> bills;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = context.glass.isDark;
    final total = bills.fold<double>(0, (s, b) => s + b.amount);
    return _StoryCard(
      key: const ValueKey('place_card_money'),
      title: 'Spent here · ${rupees(total)}',
      trailing: AscentSmallButton.ghost(
        key: const ValueKey('visit_new_bill'),
        label: 'Add',
        glyph: AscentGlyph.plus,
        onPressed: () => showBillSheet(
          context,
          tripId: visit.tripId,
          visitId: visit.id,
          title: visit.name,
        ),
      ),
      child: Column(
        children: [
          for (final (i, b) in bills.indexed) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 42),
                child: Divider(height: 17, color: t.separator),
              ),
            Row(
              key: ValueKey('visit_bill_${b.id}'),
              children: [
                IconTile(
                  icon: billIcon(b.category),
                  tint: KindTints.of(b.category, dark: dark),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        splitLine(b, trip),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  rupees(b.amount),
                  style: AscentTextStyles.value.copyWith(
                    color: t.label,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PeopleCard extends ConsumerWidget {
  const _PeopleCard({required this.visit, required this.trip});
  final VisitRow visit;
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final picked = {
      for (final a in trip.attendance)
        if (a.visitId == visit.id) a.personId,
    };
    final everyone = picked.isEmpty;
    Future<void> toggle(String id) async {
      HapticFeedback.selectionClick();
      final now = everyone ? trip.people.map((p) => p.id).toSet() : {...picked};
      now.contains(id) ? now.remove(id) : now.add(id);
      await ref
          .read(travelServiceProvider)
          .setVisitPeople(
            visit.id,
            now.length == trip.people.length ? const [] : now,
          );
    }

    return _StoryCard(
      key: const ValueKey('place_card_people'),
      title: 'Who was here',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            everyone
                ? 'Everyone. Tap a name to leave them out of bills here.'
                : 'Bills here are shared by the people ticked.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s12),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final p in trip.people)
                AppChip(
                  key: ValueKey('visit_person_${p.name}'),
                  label: p.isMe ? 'You' : p.name,
                  icon: everyone || picked.contains(p.id)
                      ? AppIcons.checkCircle
                      : AppIcons.radioButtonUnchecked,
                  isSelected: everyone || picked.contains(p.id),
                  onTap: () => toggle(p.id),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Writing the note: owns its field, so it outlives the closing animation.
class _NotePanel extends StatefulWidget {
  const _NotePanel({required this.initial});
  final String initial;

  @override
  State<_NotePanel> createState() => _NotePanelState();
}

class _NotePanelState extends State<_NotePanel> {
  late final _c = TextEditingController(text: widget.initial);
  final _focus = FocusNode();

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpace.s16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.initial.trim().isEmpty ? 'Add a note' : 'Edit note',
          style: AscentTextStyles.homeTitle.copyWith(
            color: context.tokens.label,
          ),
        ),
        const SizedBox(height: AppSpace.s12),
        AppTextField(
          key: const ValueKey('visit_note'),
          controller: _c,
          focusNode: _focus,
          autofocus: true,
          hintText: 'e.g. Best prawn curry, sit by the window',
          maxLines: 8,
          minLines: 4,
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: AppSpace.s8),
        ThoughtFormatBar(controller: _c, focusNode: _focus),
        const SizedBox(height: AppSpace.s12),
        AscentButton.primary(
          key: const ValueKey('visit_note_save'),
          label: 'Save note',
          icon: AppIcons.check,
          expanded: true,
          onPressed: () => Navigator.of(context).pop(_c.text),
        ),
      ],
    ),
  );
}

/// "Name this place": owns its field, so it outlives the closing animation.
class _RenamePanel extends StatefulWidget {
  const _RenamePanel({required this.initial});
  final String initial;

  @override
  State<_RenamePanel> createState() => _RenamePanelState();
}

class _RenamePanelState extends State<_RenamePanel> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpace.s16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Name this place',
          style: AscentTextStyles.homeTitle.copyWith(
            color: context.tokens.label,
          ),
        ),
        const SizedBox(height: AppSpace.s12),
        AppTextField(
          key: const ValueKey('place_rename_field'),
          controller: _c,
          autofocus: true,
          hintText: 'e.g. Baga beach',
          textCapitalization: TextCapitalization.words,
          onSubmitted: (t) => Navigator.of(context).pop(t),
        ),
        const SizedBox(height: AppSpace.s12),
        AscentButton.primary(
          key: const ValueKey('place_rename_save'),
          label: 'Save name',
          expanded: true,
          onPressed: () => Navigator.of(context).pop(_c.text),
        ),
      ],
    ),
  );
}

/// Typing a place by name (no location).
class _Manual extends StatelessWidget {
  const _Manual({required this.controller, required this.onSave});
  final TextEditingController controller;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.icon(
              icon: AppIcons.close,
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.s16),
            children: [
              Text(
                'Add a place',
                style: AscentTextStyles.greeting.copyWith(
                  color: t.label,
                  fontSize: 26,
                ),
              ),
              const SizedBox(height: AppSpace.s8),
              Text(
                'A place you went, or one you plan to visit.',
                style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: AppSpace.s16),
              AppTextField(
                key: const ValueKey('visit_manual_name'),
                controller: controller,
                autofocus: true,
                hintText: 'e.g. Baga beach',
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => onSave(),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: AscentButton.primary(
            key: const ValueKey('visit_manual_save'),
            label: 'Save place',
            icon: AppIcons.check,
            expanded: true,
            onPressed: onSave,
          ),
        ),
      ],
    );
  }
}

/// "Paid by Ravi · Asha ₹200 · You ₹650", from the bill's shares.
String splitLine(TripExpenseRow b, TripView? trip) {
  if (trip == null) return 'Your expense';
  final payer = b.paidBy == null ? 'You' : trip.nameOf(b.paidBy);
  final shares = trip.shares.where((x) => x.expenseId == b.id).toList();
  final paid = 'Paid by ${payer == 'You' ? 'you' : payer}';
  if (shares.length <= 1) return paid;
  final each = shares.first.amount;
  final even = shares.every((x) => (x.amount - each).abs() < 0.01);
  final mode = SplitMode.from(b.splitMode);
  if (even) {
    return '$paid · ${rupees(each)} each, split ${shares.length} ways';
  }
  final parts = [
    for (final s in shares) '${trip.nameOf(s.personId)} ${rupees(s.amount)}',
  ].join(' · ');
  return '$paid · ${mode?.label ?? 'Split'}: $parts';
}
