import 'package:ascent/shared/icons/app_icons.dart';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/travel/here_locator.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/utils/human_time.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'bill_sheet.dart';
import 'travel_ui.dart';

/// One tap of "I'm here": read the location once, save the visit, and show
/// what was filled in, ready for a bill, photos or a note.
Future<void> showHereSheet(BuildContext context) {
  HapticFeedback.selectionClick();
  return showAscentSheet<void>(
    context: context,
    fullScreen: true,
    closeButton: true,
    builder: (_) => const VisitSheet(),
  );
}

/// Adds a place by name, without reading the location.
Future<void> showAddPlaceSheet(BuildContext context, {String? tripId}) =>
    showAscentSheet<void>(
      context: context,
      fullScreen: true,
      closeButton: true,
      builder: (_) => VisitSheet(manual: true, tripId: tripId),
    );

/// Opens a saved visit.
Future<void> showVisitSheet(BuildContext context, String visitId) =>
    showAscentSheet<void>(
      context: context,
      fullScreen: true,
      closeButton: true,
      builder: (_) => VisitSheet(visitId: visitId),
    );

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

class VisitSheet extends ConsumerStatefulWidget {
  /// With no [visitId], the sheet locates you and creates the visit.
  const VisitSheet({super.key, this.visitId, this.manual = false, this.tripId});
  final String? visitId;

  /// Type the place instead of locating.
  final bool manual;

  /// Trip for a typed place (defaults to the live trip).
  final String? tripId;

  @override
  ConsumerState<VisitSheet> createState() => _VisitSheetState();
}

class _VisitSheetState extends ConsumerState<VisitSheet> {
  String? _id;
  bool _locating = false;
  HereProblem? _problem;
  List<PlaceGuess> _guesses = const [];
  final _manual = TextEditingController();
  final _note = TextEditingController();
  bool _editingNote = false;

  @override
  void initState() {
    super.initState();
    _id = widget.visitId;
    if (_id == null && !widget.manual) {
      _locating = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
    }
  }

  @override
  void dispose() {
    _manual.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    final here = await ref.read(hereLocatorProvider).locate();
    if (!mounted) return;
    if (!here.found) {
      setState(() {
        _locating = false;
        _problem = here.problem;
      });
      return;
    }
    final travel = ref.read(travelServiceProvider);
    final best = here.guesses.firstOrNull;
    final id = await travel.addVisit(
      name: best?.name ?? 'Place near you',
      area: best?.area,
      fix: here.fix,
      kind: best?.kind,
      weather: here.weather,
      named: best != null,
    );
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() {
      _id = id;
      _guesses = here.guesses;
      _locating = false;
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
    if (mounted) {
      setState(() {
        _id = id;
        _problem = null;
      });
    }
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
        message: 'Visit deleted',
        onUndo: () => travel.restoreVisit(v.id, at),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    Widget body;
    if (_locating) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s40),
        child: Column(
          children: [
            const CupertinoActivityIndicator(radius: 14),
            const SizedBox(height: AppSpace.s16),
            Text(
              'Finding where you are…',
              style: AscentTextStyles.body.copyWith(color: g.inkSecondary),
            ),
          ],
        ),
      );
    } else if (_id == null) {
      body = _Manual(
        problem: _problem,
        controller: _manual,
        onSave: _saveManual,
      );
    } else {
      final visit = ref.watch(visitProvider(_id!)).value;
      body = visit == null
          ? const SizedBox(height: 160)
          : _Detail(
              visit: visit,
              guesses: _guesses,
              note: _note,
              editingNote: _editingNote,
              onEditNote: () => setState(() {
                _note.text = visit.note ?? '';
                _editingNote = true;
              }),
              onSaveNote: () async {
                await ref
                    .read(travelServiceProvider)
                    .editVisit(visit.id, note: Value(_note.text.trim()));
                if (mounted) setState(() => _editingNote = false);
              },
              onDelete: () => _delete(visit),
            );
    }
    return SingleChildScrollView(
      primary: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        0,
        AppSpace.s20,
        AppSpace.s24,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: body,
      ),
    );
  }
}

class _Manual extends StatelessWidget {
  const _Manual({
    required this.problem,
    required this.controller,
    required this.onSave,
  });
  final HereProblem? problem;
  final TextEditingController controller;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final why = switch (problem) {
      null => 'Add a place you went, or one you plan to visit.',
      HereProblem.permissionDenied =>
        "Location is off for Ascent, so type where you are. You can allow it later in Settings.",
      HereProblem.locationOff =>
        'Your phone’s location is switched off. Type where you are instead.',
      _ => "Couldn't get a location fix. Type where you are instead.",
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          problem == null ? 'Add a place' : 'Where are you?',
          style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
        ),
        const SizedBox(height: AppSpace.s8),
        Text(
          why,
          style: AscentTextStyles.supportingText.copyWith(
            color: g.inkSecondary,
          ),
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
        const SizedBox(height: AppSpace.s16),
        AscentButton.primary(
          key: const ValueKey('visit_manual_save'),
          label: 'Save visit',
          expanded: true,
          onPressed: onSave,
        ),
      ],
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({
    required this.visit,
    required this.guesses,
    required this.note,
    required this.editingNote,
    required this.onEditNote,
    required this.onSaveNote,
    required this.onDelete,
  });
  final VisitRow visit;
  final List<PlaceGuess> guesses;
  final TextEditingController note;
  final bool editingNote;
  final VoidCallback onEditNote, onSaveNote, onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final travel = ref.read(travelServiceProvider);
    final trip = visit.tripId == null
        ? null
        : ref.watch(tripProvider(visit.tripId!)).value;
    final photos = ref.watch(visitPhotosProvider(visit.id)).value ?? const [];
    final bills = ref.watch(visitBillsProvider(visit.id)).value ?? const [];
    final others = guesses.where((x) => x.name != visit.name).toList();
    final t = context.tokens;
    final billTotal = bills.fold<double>(0, (s, b) => s + b.amount);
    final when = humanWhen(visit.at);
    final facts = [
      when.isEmpty ? when : when[0].toUpperCase() + when.substring(1),
      if (visit.weather != null) visit.weather!,
      if (trip != null) '${trip.trip.name} trip',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            VisitTile(kind: visit.kind, size: 44),
            const SizedBox(width: AppSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    visit.name,
                    key: const ValueKey('visit_name'),
                    style: AscentTextStyles.pageTitle.copyWith(color: g.ink),
                  ),
                  if (visit.area != null)
                    Text(
                      visit.area!,
                      style: AscentTextStyles.supportingText.copyWith(
                        color: g.inkSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s12),
        for (final (icon, label, value) in [
          (AppIcons.schedule, 'When', facts.first),
          if (visit.weather != null)
            (AppIcons.wbSunny, 'Weather', visit.weather!),
          if (trip != null) (AppIcons.luggage, 'Trip', trip.trip.name),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s8),
            child: Row(
              children: [
                Icon(icon, size: 18, color: context.tokens.labelTertiary),
                const SizedBox(width: AppSpace.s8),
                SizedBox(
                  width: 72,
                  child: Text(
                    label,
                    style: AscentTextStyles.meta.copyWith(
                      color: context.tokens.labelTertiary,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: AscentTextStyles.row.copyWith(
                      color: context.tokens.label,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s16),
          Text(
            'Not the right place?',
            style: AscentTextStyles.caption.copyWith(color: g.inkSecondary),
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final o in others)
                AppChip(
                  key: ValueKey('visit_guess_${o.name}'),
                  label: o.name,
                  icon: visitIcon(o.kind),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    travel.editVisit(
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
        // What you saved, shown plainly: note, bills with the split, photos.
        _Section(
          title: 'Note',
          action: editingNote
              ? null
              : (visit.note ?? '').isEmpty
              ? 'Add note'
              : 'Edit',
          actionKey: const ValueKey('visit_add_note'),
          onAction: onEditNote,
        ),
        if (editingNote) ...[
          AppTextField(
            key: const ValueKey('visit_note'),
            controller: note,
            autofocus: true,
            hintText: 'e.g. Best prawn curry, sit by the window',
            maxLines: 4,
            minLines: 2,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppSpace.s8),
          AscentButton.primary(
            key: const ValueKey('visit_note_save'),
            label: 'Save note',
            icon: AppIcons.check,
            expanded: true,
            onPressed: onSaveNote,
          ),
        ] else if ((visit.note ?? '').isNotEmpty)
          _Box(
            child: Text(
              visit.note!,
              key: const ValueKey('visit_note_text'),
              style: AscentTextStyles.row.copyWith(color: t.label),
            ),
          )
        else
          const _Quiet('Nothing written yet. What do you want to remember?'),
        _Section(
          title: 'Bills',
          trailing: bills.isEmpty ? null : rupees(billTotal),
          action: 'Add bill',
          actionKey: const ValueKey('visit_add_bill'),
          onAction: () => showBillSheet(
            context,
            tripId: visit.tripId,
            visitId: visit.id,
            title: visit.name,
          ),
        ),
        if (bills.isEmpty)
          Text(
            trip == null
                ? 'No bills yet.'
                : 'No bills yet. Add one and Ascent splits it with the trip.',
            style: AscentTextStyles.meta.copyWith(
              color: t.labelTertiary,
              fontSize: 14,
            ),
          )
        else
          _Box(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (final (i, b) in bills.indexed)
                  Container(
                    key: ValueKey('visit_bill_${b.id}'),
                    constraints: const BoxConstraints(minHeight: 56),
                    decoration: BoxDecoration(
                      border: i == 0
                          ? null
                          : Border(top: BorderSide(color: t.lineFaint)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                b.title,
                                style: AscentTextStyles.row.copyWith(
                                  color: t.label,
                                ),
                              ),
                              Text(
                                _splitLine(b, trip),
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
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
            ),
          ),
        _Section(
          title: 'Photos',
          trailing: photos.isEmpty ? null : '${photos.length}',
          action: 'Add photos',
          actionKey: const ValueKey('visit_add_photos'),
          onAction: () => addVisitPhotos(context, ref, visit.id),
        ),
        if (photos.isEmpty)
          const _Quiet('No photos yet.')
        else
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final ph in photos)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(
                    File(ph.path),
                    width: 100,
                    height: 100,
                    fit: BoxFit.cover,
                    cacheWidth: 300,
                    errorBuilder: (_, _, _) => Container(
                      width: 100,
                      height: 100,
                      color: t.recessed,
                      child: Icon(AppIcons.image, color: t.labelTertiary),
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: AppSpace.s24),
        Align(
          alignment: Alignment.center,
          child: AscentButton.destructive(
            key: const ValueKey('visit_delete'),
            label: 'Delete this place',
            compact: true,
            onPressed: onDelete,
          ),
        ),
      ],
    );
  }
}

/// "Paid by Ravi · ₹1,600 each, split 2 ways", from the trip's shares.
String _splitLine(TripExpenseRow b, TripView? trip) {
  if (trip == null) return 'Your expense';
  final payer = b.paidBy == null ? 'you' : trip.nameOf(b.paidBy);
  final shares = trip.shares.where((x) => x.expenseId == b.id).toList();
  final paid = 'Paid by ${payer == 'You' ? 'you' : payer}';
  if (shares.length <= 1) return paid;
  final each = shares.first.amount;
  final even = shares.every((x) => (x.amount - each).abs() < 0.01);
  return even
      ? '$paid · ${rupees(each)} each, split ${shares.length} ways'
      : '$paid · split ${shares.length} ways';
}

/// A section heading in the place view with its one action on the right.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    this.trailing,
    this.action,
    this.actionKey,
    this.onAction,
  });
  final String title;
  final String? trailing, action;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s20, bottom: AppSpace.s8),
      child: Row(
        children: [
          Text(
            title.toUpperCase(),
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Text(
              trailing!,
              style: AscentTextStyles.meta.copyWith(
                color: t.label,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const Spacer(),
          if (action != null)
            AscentButton.secondary(
              key: actionKey,
              label: action!,
              compact: true,
              onPressed: onAction,
            ),
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: context.tokens.region,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.tokens.separator),
    ),
    child: child,
  );
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AscentTextStyles.meta.copyWith(
      color: context.tokens.labelTertiary,
      fontSize: 14,
    ),
  );
}
