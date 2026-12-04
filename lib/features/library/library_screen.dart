import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/library/library_providers.dart';
import '../../core/library/library_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/icon_tile.dart';
import 'library_reader.dart';
import 'note_editor.dart';

/// Colour and icon for a kind of item.
(IconData, Color) libraryLook(BuildContext context, String kind) {
  final t = context.tokens;
  return switch (LibraryKind.from(kind)) {
    LibraryKind.note => (AppIcons.editNote, t.think),
    LibraryKind.pdf => (AppIcons.description, t.danger),
    LibraryKind.docx => (AppIcons.description, t.action),
    LibraryKind.txt => (AppIcons.notes, t.labelSecondary),
  };
}

/// "PDF · 42% · 12 min", the one meta line for an item.
String libraryMeta(LibraryItemRow i) {
  final pct = (libraryProgress(i) * 100).round();
  return [
    LibraryKind.from(i.kind).label,
    if (i.status == LibraryStatus.done.name)
      'Finished'
    else if (pct > 0)
      '$pct%'
    else
      'Not started',
    if (i.kind == LibraryKind.pdf.name && (i.pageCount ?? 0) > 0)
      '${i.pageCount} pages',
    if (i.minutesRead > 0) '${i.minutesRead} min read',
  ].join(' · ');
}

/// Your notes, PDFs and documents, sorted onto shelves, with a reading
/// tracker (reading / to read / finished) and a Continue card for what
/// you last opened.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  LibraryStatus? _status;
  LibraryKind? _kind;

  Future<void> _add() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Add to Library',
      actions: const [
        AscentAction('note', 'Write a note', AppIcons.editNote),
        AscentAction(
          'file',
          'Import a PDF, Word or text file',
          AppIcons.attachFile,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    if (pick == 'note') {
      await showNoteEditor(context);
    } else {
      await importLibraryFile(context, ref);
    }
  }

  Future<void> _more(LibraryItemRow i) async {
    final status = LibraryStatus.from(i.status);
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: i.title,
      actions: [
        const AscentAction('open', 'Open', AppIcons.menuBook, group: 'Read'),
        if (status != LibraryStatus.done)
          const AscentAction(
            'done',
            'Mark as finished',
            AppIcons.checkCircleOutline,
            group: 'Read',
          ),
        if (status != LibraryStatus.toRead)
          const AscentAction(
            'toRead',
            'Back to To read',
            AppIcons.bookmarkBorder,
            group: 'Read',
          ),
        const AscentAction(
          'shelf',
          'Move to shelf',
          AppIcons.folder,
          group: 'Organise',
        ),
        const AscentAction(
          'rename',
          'Rename',
          AppIcons.edit,
          group: 'Organise',
        ),
        const AscentAction(
          'things',
          'Add to Things (today)',
          AppIcons.addTask,
          group: 'Plan',
        ),
        const AscentAction(
          'delete',
          'Delete',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    final lib = ref.read(libraryServiceProvider);
    switch (pick) {
      case 'open':
        await openLibraryItem(context, i);
      case 'done':
        await lib.setStatus(i.id, LibraryStatus.done);
        if (mounted) {
          AscentSnackBar.applaud(context, message: 'Finished “${i.title}”');
        }
      case 'toRead':
        await lib.setStatus(i.id, LibraryStatus.toRead);
      case 'shelf':
        final shelf = await pickShelf(context, ref, current: i.shelf);
        if (shelf != null) await lib.moveToShelf(i.id, shelf.$1);
      case 'rename':
        final name = await _askText(context, 'Rename', i.title);
        if (name != null && name.trim().isNotEmpty) {
          await lib.rename(i.id, name);
        }
      case 'things':
        await lib.addToThings(i.id);
        if (mounted) {
          AscentSnackBar.show(context, message: 'Added to Things for today');
        }
      case 'delete':
        await lib.delete(i.id);
        if (mounted) {
          AscentSnackBar.undo(
            context,
            message: 'Deleted “${i.title}”',
            onUndo: () => lib.restore(i.id),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final all = ref.watch(libraryItemsProvider).value;
    final reading = all?.where((i) => i.status == 'reading').toList() ?? [];
    final continueItem = reading
        .where((i) => i.lastOpenedAt != null)
        .firstOrNull;
    final shown = (all ?? const <LibraryItemRow>[])
        .where(
          (i) =>
              (_status == null || i.status == _status!.name) &&
              (_kind == null || i.kind == _kind!.name),
        )
        .toList();
    // Shelves, named ones first (A–Z), then "Not on a shelf".
    final shelves = <String?, List<LibraryItemRow>>{};
    for (final i in shown) {
      (shelves[i.shelf] ??= []).add(i);
    }
    final shelfNames = shelves.keys.whereType<String>().toList()..sort();
    final order = [...shelfNames, if (shelves.containsKey(null)) null];
    int count(LibraryStatus s) =>
        all?.where((i) => i.status == s.name).length ?? 0;

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Library',
        largeTitle: true,
        backgroundColor: Colors.transparent,
        actions: [
          AscentButton.icon(
            key: const ValueKey('library_add'),
            icon: AppIcons.add,
            tooltip: 'Add a note or file',
            onPressed: _add,
          ),
        ],
        body: all == null
            ? const SizedBox.shrink()
            : all.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: EmptyState(
                    icon: AppIcons.menuBook,
                    title: 'Your reading, in one place',
                    subtitle:
                        'Keep notes, PDFs and Word files here. Ascent remembers '
                        'where you stopped and what you finished.',
                    actionLabel: 'Write a note',
                    onAction: () => showNoteEditor(context),
                    starters: [
                      EmptyStarter(
                        label: 'Import a PDF or Word file',
                        onTap: () => importLibraryFile(context, ref),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                key: const ValueKey('library_list'),
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  // The tracker: tap to filter.
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in LibraryStatus.values)
                        AppChip(
                          key: ValueKey('library_status_${s.name}'),
                          label: '${s.label} ${count(s)}',
                          isSelected: _status == s,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _status = _status == s ? null : s);
                          },
                        ),
                    ],
                  ),
                  if (continueItem != null && _status == null) ...[
                    const SizedBox(height: 16),
                    _ContinueCard(item: continueItem),
                  ],
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        AppChip(
                          label: 'All',
                          isSelected: _kind == null,
                          onTap: () => setState(() => _kind = null),
                        ),
                        for (final k in LibraryKind.values)
                          if (all.any((i) => i.kind == k.name)) ...[
                            const SizedBox(width: 8),
                            AppChip(
                              key: ValueKey('library_kind_${k.name}'),
                              label: k == LibraryKind.note
                                  ? 'Notes'
                                  : '${k.label}s',
                              isSelected: _kind == k,
                              onTap: () =>
                                  setState(() => _kind = _kind == k ? null : k),
                            ),
                          ],
                      ],
                    ),
                  ),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 32),
                      child: Text(
                        'Nothing here yet.',
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.row.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ),
                  for (final shelf in order) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
                      child: Text(
                        '${shelf ?? 'Not on a shelf'}  ${shelves[shelf]!.length}',
                        key: ValueKey('library_shelf_${shelf ?? 'none'}'),
                        style: AscentTextStyles.homeTitle.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                    for (final i in shelves[shelf]!)
                      _ItemRow(
                        item: i,
                        onTap: () => openLibraryItem(context, i),
                        onMore: () => _more(i),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.item});
  final LibraryItemRow item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final (icon, tint) = libraryLook(context, item.kind);
    final p = libraryProgress(item);
    return Container(
      key: const ValueKey('library_continue'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'CONTINUE READING',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconTile(icon: icon, tint: tint, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    Text(
                      libraryMeta(item),
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: p,
              minHeight: 6,
              color: tint,
              backgroundColor: t.lineFaint,
            ),
          ),
          const SizedBox(height: 12),
          AscentButton.primary(
            key: const ValueKey('library_continue_open'),
            label: 'Continue',
            icon: AppIcons.menuBook,
            expanded: true,
            onPressed: () => openLibraryItem(context, item),
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.onTap,
    required this.onMore,
  });
  final LibraryItemRow item;
  final VoidCallback onTap, onMore;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (icon, tint) = libraryLook(context, item.kind);
    final p = libraryProgress(item);
    final done = item.status == LibraryStatus.done.name;
    return InkWell(
      key: ValueKey('library_item_${item.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onLongPress: onMore,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            IconTile(icon: icon, tint: tint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(
                      color: done ? t.labelSecondary : t.label,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    libraryMeta(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: done ? t.success : t.labelTertiary,
                    ),
                  ),
                  if (p > 0 && !done) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: p,
                        minHeight: 3,
                        color: tint,
                        backgroundColor: t.lineFaint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            AscentButton.icon(
              icon: AppIcons.moreHoriz,
              tooltip: 'More for ${item.title}',
              onPressed: onMore,
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the right reader for an item.
Future<void> openLibraryItem(BuildContext context, LibraryItemRow i) =>
    Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute(builder: (_) => LibraryReader(id: i.id)));

/// Picks a PDF, Word or text file, files it on a shelf and opens it.
Future<void> importLibraryFile(BuildContext context, WidgetRef ref) async {
  try {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'docx', 'txt', 'md'],
    );
    if (!context.mounted || files.isEmpty) return;
    final f = files.single;
    if (f.path == null) return;
    final shelf = await pickShelf(context, ref, current: null);
    if (!context.mounted) return;
    final id = await ref
        .read(libraryServiceProvider)
        .importFile(f.path!, name: f.name, shelf: shelf?.$1);
    if (!context.mounted) return;
    HapticFeedback.lightImpact();
    final item = await ref.read(libraryServiceProvider).get(id);
    if (item != null && context.mounted) await openLibraryItem(context, item);
  } on ArgumentError catch (e) {
    if (context.mounted) AscentSnackBar.error(context, message: '${e.message}');
  } on FormatException {
    if (context.mounted) {
      AscentSnackBar.error(context, message: "That file couldn't be read.");
    }
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(
        context,
        message: "Couldn't open your files. Check file access in Settings.",
      );
    }
  }
}

/// Chooses a shelf: an existing one, a new one, or none. Returns null when
/// cancelled; `(null,)` means "no shelf".
Future<(String?,)?> pickShelf(
  BuildContext context,
  WidgetRef ref, {
  required String? current,
}) async {
  final shelves =
      (ref.read(libraryItemsProvider).value ?? const <LibraryItemRow>[])
          .map((i) => i.shelf)
          .whereType<String>()
          .toSet()
          .toList()
        ..sort();
  final pick = await showAscentActionMenu<String>(
    context: context,
    title: 'Which shelf?',
    actions: [
      for (final s in shelves)
        AscentAction('s:$s', s, AppIcons.folder, group: 'Shelves'),
      const AscentAction('new', 'New shelf', AppIcons.createNewFolder),
      const AscentAction('none', 'No shelf', AppIcons.folderOff),
    ],
  );
  if (pick == null || !context.mounted) return null;
  if (pick == 'none') return (null,);
  if (pick.startsWith('s:')) return (pick.substring(2),);
  final name = await _askText(context, 'New shelf', '', hint: 'e.g. Study');
  if (name == null || name.trim().isEmpty) return null;
  return (name.trim(),);
}

Future<String?> _askText(
  BuildContext context,
  String title,
  String initial, {
  String? hint,
}) => showAscentSheet<String>(
  context: context,
  builder: (_) => _TextPanel(title: title, initial: initial, hint: hint),
);

class _TextPanel extends StatefulWidget {
  const _TextPanel({required this.title, required this.initial, this.hint});
  final String title, initial;
  final String? hint;

  @override
  State<_TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<_TextPanel> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: AscentTextStyles.homeTitle.copyWith(
            color: context.tokens.label,
          ),
        ),
        const SizedBox(height: 12),
        AppTextField(
          key: const ValueKey('library_text_field'),
          controller: _c,
          autofocus: true,
          hintText: widget.hint,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        const SizedBox(height: 12),
        AscentButton.primary(
          key: const ValueKey('library_text_save'),
          label: 'Save',
          expanded: true,
          onPressed: () => Navigator.of(context).pop(_c.text),
        ),
      ],
    ),
  );
}
