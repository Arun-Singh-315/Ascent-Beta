import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';
import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'thought_actions.dart';

enum _MergeOriginals { archive, remove, keep }

Future<bool> showThoughtMerge(
  BuildContext context,
  AppDatabase db,
  List<Thought> thoughts,
) async {
  if (thoughts.length < 2) return false;
  return await showAscentSheet<bool>(
        context: context,
        framed: false,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => _ThoughtMergeSheet(db: db, thoughts: thoughts),
      ) ??
      false;
}

class _ThoughtMergeSheet extends StatefulWidget {
  const _ThoughtMergeSheet({required this.db, required this.thoughts});
  final AppDatabase db;
  final List<Thought> thoughts;

  @override
  State<_ThoughtMergeSheet> createState() => _ThoughtMergeSheetState();
}

class _ThoughtMergeSheetState extends State<_ThoughtMergeSheet> {
  late final sources = [...widget.thoughts];
  late final controller = TextEditingController(
    text: sources.map((n) => n.content).join('\n\n'),
  );
  // Default to archiving originals so merging never leaves duplicates on Today.
  _MergeOriginals _originals = _MergeOriginals.archive;
  bool _pin = false;
  bool _saving = false;
  bool _previewEdited = false;
  String? _error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _syncPreview() {
    if (!_previewEdited) {
      controller.text = sources.map((n) => n.content).join('\n\n');
    }
  }

  Future<void> _save(BuildContext sheetContext) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final merged = await ThoughtActions(widget.db).merge(
        sources,
        content: controller.text,
        archiveSources: _originals == _MergeOriginals.archive,
        pin: _pin,
      );
      final deletedSnapshots = <ThoughtDeletion>[];
      if (_originals == _MergeOriginals.remove) {
        for (final s in sources) {
          final snap = await widget.db.thoughtDao.deleteThoughtForUndo(s.id);
          if (snap != null) deletedSnapshots.add(snap);
        }
      }
      if (!sheetContext.mounted) return;
      final undoContext = Navigator.of(
        sheetContext,
        rootNavigator: true,
      ).context;
      Navigator.pop(sheetContext, true);
      showUndoSnackbar(
        undoContext,
        message: switch (_originals) {
          _MergeOriginals.archive => 'Merged · originals archived',
          _MergeOriginals.remove => 'Merged · originals removed',
          _MergeOriginals.keep => 'Merged into one thought',
        },
        onUndo: () async {
          for (final snap in deletedSnapshots) {
            await widget.db.thoughtDao.restoreThoughtDeletion(snap);
          }
          if (_originals == _MergeOriginals.remove) {
            await widget.db.thoughtDao.deleteThought(merged.id);
            return;
          }
          final undone = await ThoughtActions(widget.db).undoMerge(merged.id);
          if (!undone && undoContext.mounted) {
            AscentSnackBar.error(
              undoContext,
              message:
                  'This merge changed since saving. Your newer work was kept.',
            );
          }
        },
      );
    } catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure is StateError
              ? failure.message.toString()
              : 'Could not merge. Review the text and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PopScope(
      canPop: !_saving,
      child: Material(
        color: t.surface,
        borderRadius: const BorderRadius.vertical(top: AppGeometry.radiusr24),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .9,
          ),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(
              top: AppGeometry.radiusr24,
            ),
            border: Border.all(color: t.separator),
          ),
          padding: EdgeInsets.fromLTRB(
            AppSpace.s20,
            AppSpace.s16,
            AppSpace.s20,
            AppSpace.s20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Merge ${sources.length} thoughts',
                        style: AscentTextStyles.nowTitle.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                    AscentButton.icon(
                      icon: AppIcons.close,
                      tooltip: 'Close',
                      onPressed: _saving ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s12,
                    vertical: AppSpace.s4,
                  ),
                  decoration: BoxDecoration(
                    color: t.recessed.withValues(alpha: .5),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.separator),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < sources.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: t.separator),
                        Row(
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Text(
                                  '${i + 1}. ${sources[i].content}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.label,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Move note ${i + 1} up',
                              visualDensity: VisualDensity.compact,
                              onPressed: _saving || i == 0
                                  ? null
                                  : () => setState(() {
                                      final src = sources.removeAt(i);
                                      sources.insert(i - 1, src);
                                      _syncPreview();
                                    }),
                              icon: Icon(
                                AppIcons.arrowUpward,
                                size: 16,
                                color: t.labelSecondary,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Move note ${i + 1} down',
                              visualDensity: VisualDensity.compact,
                              onPressed: _saving || i == sources.length - 1
                                  ? null
                                  : () => setState(() {
                                      final src = sources.removeAt(i);
                                      sources.insert(i + 1, src);
                                      _syncPreview();
                                    }),
                              icon: Icon(
                                AppIcons.arrowDownward,
                                size: 16,
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.s12),
                Text(
                  'MERGED NOTE',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.s4),
                AppTextField(
                  controller: controller,
                  onChanged: (_) => _previewEdited = true,
                  enabled: !_saving,
                  minLines: 4,
                  maxLines: 8,
                  hintText: 'Combined text',
                ),
                const SizedBox(height: AppSpace.s12),
                Text(
                  'ORIGINALS',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.s4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.s12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.separator),
                  ),
                  child: Column(
                    children: [
                      _OptionLine(
                        title: 'Archive originals',
                        subtitle: 'Clears Today · keeps linked tasks safe',
                        selected: _originals == _MergeOriginals.archive,
                        onTap: _saving
                            ? null
                            : () => setState(
                                () => _originals = _MergeOriginals.archive,
                              ),
                      ),
                      Divider(height: 1, color: t.separator),
                      _OptionLine(
                        title: 'Remove originals',
                        subtitle: 'Deletes old notes (Undo available)',
                        selected: _originals == _MergeOriginals.remove,
                        onTap: _saving
                            ? null
                            : () => setState(
                                () => _originals = _MergeOriginals.remove,
                              ),
                      ),
                      Divider(height: 1, color: t.separator),
                      _OptionLine(
                        title: 'Keep originals',
                        subtitle: 'Leaves both old and merged notes',
                        selected: _originals == _MergeOriginals.keep,
                        onTap: _saving
                            ? null
                            : () => setState(
                                () => _originals = _MergeOriginals.keep,
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.s8),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _saving ? null : () => setState(() => _pin = !_pin),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        AscentTick(done: _pin, size: 18),
                        const SizedBox(width: 10),
                        Text(
                          'Pin merged note',
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpace.s4),
                  Text(
                    _error!,
                    style: AscentTextStyles.meta.copyWith(color: t.danger),
                  ),
                ],
                const SizedBox(height: AppSpace.s12),
                AscentButton.primary(
                  label: _saving ? 'Saving…' : 'Merge thoughts',
                  expanded: true,
                  loading: _saving,
                  onPressed: _saving ? null : () => _save(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionLine extends StatelessWidget {
  const _OptionLine({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            AscentTick(done: selected, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                  Text(
                    subtitle,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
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
