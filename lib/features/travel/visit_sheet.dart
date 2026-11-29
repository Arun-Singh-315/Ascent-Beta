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
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/icon_tile.dart';
import '../../shared/widgets/thought_format_bar.dart';
import '../../shared/widgets/thought_rich_text.dart';
import 'bill_sheet.dart';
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

/// A place, told as a story: one card at a time (the place, your note,
/// photos, the money spent there, who was there) with Back / Next.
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

enum _Card { place, note, photos, money, people }

class _PlaceStoryState extends ConsumerState<PlaceStory> {
  String? _id;
  bool _locating = false;
  HereProblem? _problem;
  List<PlaceGuess> _guesses = const [];
  final _page = PageController();
  int _index = 0;
  final _manual = TextEditingController();
  final _note = TextEditingController();
  final _noteFocus = FocusNode();
  bool _editingNote = false;

  @override
  void initState() {
    super.initState();
    _id = widget.visitId;
    if (_id == null && widget.locate) _startHere();
  }

  @override
  void dispose() {
    _page.dispose();
    _manual.dispose();
    _note.dispose();
    _noteFocus.dispose();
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

  List<_Card> _cards(TripView? trip) => [
    _Card.place,
    _Card.note,
    _Card.photos,
    _Card.money,
    if (trip != null) _Card.people,
  ];

  void _go(int i, int count) {
    if (i < 0) return;
    if (i >= count) {
      Navigator.of(context).maybePop();
      return;
    }
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    _page.animateToPage(
      i,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _jump(_Card c, List<_Card> cards) => _go(cards.indexOf(c), cards.length);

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
    final cards = _cards(trip);
    final last = _index == cards.length - 1;
    final kindTint = KindTints.of(visit.kind, dark: context.glass.isDark);

    Widget card(_Card c) => switch (c) {
      _Card.place => _PlaceCard(
        visit: visit,
        trip: trip,
        locating: _locating,
        problem: _problem,
        guesses: _guesses,
        notes: (visit.note ?? '').isNotEmpty,
        photos: photos.length,
        bills: bills.length,
        onRename: () => _rename(visit),
        onNext: (to) => _jump(to, cards),
      ),
      _Card.note => _NoteCard(
        visit: visit,
        controller: _note,
        focus: _noteFocus,
        editing: _editingNote,
        onEdit: () => setState(() {
          _note.text = visit.note ?? '';
          _editingNote = true;
          _noteFocus.requestFocus();
        }),
        onSave: () async {
          await ref
              .read(travelServiceProvider)
              .editVisit(visit.id, note: Value(_note.text.trim()));
          HapticFeedback.lightImpact();
          if (mounted) setState(() => _editingNote = false);
        },
      ),
      _Card.photos => _PhotosCard(visit: visit, photos: photos),
      _Card.money => _MoneyCard(visit: visit, trip: trip, bills: bills),
      _Card.people => _PeopleCard(visit: visit, trip: trip!),
    };

    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Close, story bars and More.
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  AscentButton.icon(
                    key: const ValueKey('place_close'),
                    icon: AppIcons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        for (var k = 0; k < cards.length; k++) ...[
                          if (k > 0) const SizedBox(width: 4),
                          Expanded(
                            child: Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: k <= _index ? kindTint : t.lineFaint,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  AscentButton.icon(
                    key: const ValueKey('place_more'),
                    icon: AppIcons.moreHoriz,
                    tooltip: 'More',
                    onPressed: () => _more(visit),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _page,
                onPageChanged: (i) => setState(() => _index = i),
                children: [
                  for (final c in cards)
                    ListView(
                      key: ValueKey('place_card_${c.name}'),
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      children: [card(c)],
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: AscentButton.outlined(
                      key: const ValueKey('place_back'),
                      label: 'Back',
                      icon: AppIcons.arrowBack,
                      expanded: true,
                      onPressed: _index == 0
                          ? null
                          : () => _go(_index - 1, cards.length),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: AscentButton.primary(
                      key: const ValueKey('place_next'),
                      label: last ? 'Done' : 'Next',
                      icon: last ? AppIcons.check : AppIcons.arrowForward,
                      iconAtEnd: !last,
                      expanded: true,
                      onPressed: () => _go(_index + 1, cards.length),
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
}

/// The title of a story card: a short label and an optional count.
class _CardTitle extends StatelessWidget {
  const _CardTitle(this.title, {this.trailing});
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AscentTextStyles.greeting.copyWith(
                color: t.label,
                fontSize: 24,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: AscentTextStyles.value.copyWith(color: t.label),
            ),
        ],
      ),
    );
  }
}

class _PlaceCard extends ConsumerWidget {
  const _PlaceCard({
    required this.visit,
    required this.trip,
    required this.locating,
    required this.problem,
    required this.guesses,
    required this.notes,
    required this.photos,
    required this.bills,
    required this.onRename,
    required this.onNext,
  });
  final VisitRow visit;
  final TripView? trip;
  final bool locating;
  final HereProblem? problem;
  final List<PlaceGuess> guesses;
  final bool notes;
  final int photos, bills;
  final VoidCallback onRename;
  final ValueChanged<_Card> onNext;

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
    final facts = [
      if (when.isNotEmpty) when[0].toUpperCase() + when.substring(1),
      if (visit.area != null) visit.area!,
      if (visit.weather != null) visit.weather!,
      if (trip != null) '${trip!.trip.name} trip',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconTile(icon: visitIcon(visit.kind), tint: tint, size: 72),
        ),
        const SizedBox(height: AppSpace.s16),
        Text(
          visit.named
              ? visit.name
              : (locating ? 'Finding this place…' : 'New place'),
          key: const ValueKey('visit_name'),
          style: AscentTextStyles.greeting.copyWith(
            color: t.label,
            fontSize: 30,
          ),
        ),
        if (locating) ...[
          const SizedBox(height: AppSpace.s8),
          Row(
            children: [
              const CupertinoActivityIndicator(radius: 8),
              const SizedBox(width: 8),
              Text(
                'Saved. Adding the name and weather…',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpace.s8),
        for (final f in facts)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              f,
              style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
            ),
          ),
        if (problemText != null || !visit.named && !locating) ...[
          const SizedBox(height: AppSpace.s12),
          if (problemText != null)
            Text(
              problemText,
              style: AscentTextStyles.meta.copyWith(color: t.warning),
            ),
          const SizedBox(height: AppSpace.s8),
          Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.primary(
              key: const ValueKey('place_name_it'),
              label: 'Name this place',
              icon: AppIcons.edit,
              compact: true,
              onPressed: onRename,
            ),
          ),
        ],
        if (others.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s16),
          Text(
            'Not the right place?',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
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
        const SizedBox(height: AppSpace.s24),
        Text(
          'WHAT’S NEXT',
          style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
        ),
        const SizedBox(height: AppSpace.s8),
        // Every next step is a real button that jumps to its card.
        Wrap(
          spacing: AppSpace.s8,
          runSpacing: AppSpace.s8,
          children: [
            AscentButton.tonal(
              key: const ValueKey('visit_add_bill'),
              label: bills == 0 ? 'Add bill' : 'Bills ($bills)',
              icon: AppIcons.receiptLong,
              compact: true,
              onPressed: () => onNext(_Card.money),
            ),
            AscentButton.tonal(
              key: const ValueKey('visit_add_note'),
              label: notes ? 'Your note' : 'Add note',
              icon: AppIcons.editNote,
              compact: true,
              onPressed: () => onNext(_Card.note),
            ),
            AscentButton.tonal(
              key: const ValueKey('visit_add_photos'),
              label: photos == 0 ? 'Add photos' : 'Photos ($photos)',
              icon: AppIcons.photoLibrary,
              compact: true,
              onPressed: () => onNext(_Card.photos),
            ),
            if (trip != null)
              AscentButton.tonal(
                key: const ValueKey('visit_who'),
                label: 'Who’s here',
                icon: AppIcons.groups,
                compact: true,
                onPressed: () => onNext(_Card.people),
              ),
          ],
        ),
      ],
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.visit,
    required this.controller,
    required this.focus,
    required this.editing,
    required this.onEdit,
    required this.onSave,
  });
  final VisitRow visit;
  final TextEditingController controller;
  final FocusNode focus;
  final bool editing;
  final VoidCallback onEdit, onSave;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final note = (visit.note ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _CardTitle('Note'),
        if (editing) ...[
          AppTextField(
            key: const ValueKey('visit_note'),
            controller: controller,
            focusNode: focus,
            hintText: 'e.g. Best prawn curry, sit by the window',
            maxLines: 8,
            minLines: 4,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppSpace.s8),
          ThoughtFormatBar(controller: controller, focusNode: focus),
          const SizedBox(height: AppSpace.s12),
          AscentButton.primary(
            key: const ValueKey('visit_note_save'),
            label: 'Save note',
            icon: AppIcons.check,
            expanded: true,
            onPressed: onSave,
          ),
        ] else if (note.isNotEmpty) ...[
          ThoughtRichText(
            note,
            key: const ValueKey('visit_note_text'),
            style: AscentTextStyles.body.copyWith(
              color: t.label,
              fontSize: 18,
              height: 1.45,
            ),
          ),
          const SizedBox(height: AppSpace.s16),
          Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.tonal(
              key: const ValueKey('visit_edit_note'),
              label: 'Edit note',
              icon: AppIcons.edit,
              compact: true,
              onPressed: onEdit,
            ),
          ),
        ] else ...[
          Text(
            'What do you want to remember about this place?',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            key: const ValueKey('visit_write_note'),
            label: 'Add note',
            icon: AppIcons.editNote,
            expanded: true,
            onPressed: onEdit,
          ),
        ],
      ],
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
        borderRadius: BorderRadius.circular(14),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CardTitle(
          'Photos',
          trailing: photos.isEmpty ? null : '${photos.length}',
        ),
        if (photos.isEmpty)
          Text(
            'Add a few pictures so this place is easy to remember.',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          )
        else
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final p in photos) thumb(p)],
          ),
        const SizedBox(height: AppSpace.s16),
        AscentButton.primary(
          key: const ValueKey('visit_pick_photos'),
          label: photos.isEmpty ? 'Add photos' : 'Add more photos',
          icon: AppIcons.photoLibrary,
          expanded: true,
          onPressed: () => addVisitPhotos(context, ref, visit.id),
        ),
      ],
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CardTitle(
          'Money here',
          trailing: bills.isEmpty ? null : rupees(total),
        ),
        if (bills.isEmpty)
          Text(
            trip == null
                ? 'Spent something here? Add it to keep track.'
                : 'Add a bill and Ascent splits it fairly: by diet, '
                      'drinks or nights.',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          )
        else
          for (final b in bills) ...[
            Container(
              key: ValueKey('visit_bill_${b.id}'),
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: t.separator),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          splitLine(b, trip),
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
            ),
          ],
        const SizedBox(height: AppSpace.s16),
        AscentButton.primary(
          key: const ValueKey('visit_new_bill'),
          label: bills.isEmpty ? 'Add bill' : 'Add another bill',
          icon: AppIcons.receiptLong,
          expanded: true,
          onPressed: () => showBillSheet(
            context,
            tripId: visit.tripId,
            visitId: visit.id,
            title: visit.name,
          ),
        ),
      ],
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _CardTitle('Who was here'),
        Text(
          everyone
              ? 'Everyone on the trip. Tap a name to leave them out of bills '
                    'here.'
              : 'Bills here are shared by the people ticked.',
          style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s16),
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
    );
  }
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
