import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/library/library_providers.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/thought_format_bar.dart';
import '../../shared/share/share_out.dart';
import 'library_screen.dart' show pickShelf;

/// Writes a new note, or edits [editing]. Only the text is needed; the
/// title defaults to its first line.
Future<void> showNoteEditor(BuildContext context, {LibraryItemRow? editing}) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => NoteEditor(editing: editing),
      ),
    );

class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, this.editing});
  final LibraryItemRow? editing;

  @override
  ConsumerState<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<NoteEditor> {
  late final _title = TextEditingController(text: widget.editing?.title ?? '');
  late final _body = TextEditingController(text: widget.editing?.body ?? '');
  final _bodyFocus = FocusNode();
  late String? _shelf = widget.editing?.shelf;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  /// Deletes the note being edited, with Undo.
  Future<void> _delete() async {
    final note = widget.editing!;
    AscentHaptics.mediumImpact();
    final lib = ref.read(libraryServiceProvider);
    await lib.delete(note.id);
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Deleted “${note.title}”',
      onUndo: () => lib.restore(note.id),
    );
    Navigator.of(context).maybePop();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_body.text.trim().isEmpty && _title.text.trim().isEmpty) {
      AscentSnackBar.show(context, message: 'Write something first.');
      return;
    }
    setState(() => _saving = true);
    final lib = ref.read(libraryServiceProvider);
    try {
      final e = widget.editing;
      if (e == null) {
        await lib.addNote(title: _title.text, body: _body.text, shelf: _shelf);
      } else {
        await lib.editNote(e.id, title: _title.text, body: _body.text);
        if (_shelf != e.shelf) await lib.moveToShelf(e.id, _shelf);
      }
      AscentHaptics.lightImpact();
      if (mounted) Navigator.of(context).pop();
    } on ArgumentError catch (e) {
      if (mounted) AscentSnackBar.error(context, message: '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // One way out (back) and one way to save, on one row.
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
              child: Row(
                children: [
                  AscentButton.icon(
                    icon: AppIcons.arrowBack,
                    tooltip: 'Back without saving',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      widget.editing == null ? 'New note' : 'Edit note',
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: Listenable.merge([_title, _body]),
                    builder: (context, _) {
                      final text = [
                        _title.text.trim(),
                        _body.text.trim(),
                      ].where((x) => x.isNotEmpty).join('\n\n');
                      return text.isEmpty
                          ? const SizedBox.shrink()
                          : AscentButton.icon(
                              key: const ValueKey('note_share'),
                              icon: AppIcons.iosShare,
                              tooltip: 'Share this note',
                              onPressed: () => showShareMenu(
                                context,
                                text,
                                title: 'Share this note',
                                subject: _title.text.trim(),
                              ),
                            );
                    },
                  ),
                  if (widget.editing != null)
                    AscentButton.icon(
                      key: const ValueKey('note_delete'),
                      icon: AppIcons.deleteOutline,
                      tooltip: 'Delete this note',
                      onPressed: _delete,
                    ),
                  const SizedBox(width: 4),
                  AscentButton.primary(
                    key: const ValueKey('note_save'),
                    label: 'Save',
                    compact: true,
                    loading: _saving,
                    onPressed: _save,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  AppTextField(
                    key: const ValueKey('note_title'),
                    controller: _title,
                    hintText: 'Title (optional)',
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 12),
                  ThoughtFormatBar(controller: _body, focusNode: _bodyFocus),
                  const SizedBox(height: 6),
                  AppTextField(
                    key: const ValueKey('note_body'),
                    controller: _body,
                    focusNode: _bodyFocus,
                    autofocus: widget.editing == null,
                    hintText: 'Write your note…',
                    minLines: 10,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Shelf',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppChip(
                      key: const ValueKey('note_shelf'),
                      label: _shelf ?? 'No shelf',
                      icon: AppIcons.folder,
                      isSelected: _shelf != null,
                      onTap: () async {
                        final s = await pickShelf(
                          context,
                          ref,
                          current: _shelf,
                        );
                        if (s != null && mounted) setState(() => _shelf = s.$1);
                      },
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
