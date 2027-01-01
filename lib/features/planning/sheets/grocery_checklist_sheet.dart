import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_planner_provider.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../../../shared/widgets/ascent_sheet.dart';
import '../../../../shared/widgets/ascent_tick.dart';

/// Opens the properly padded auto-generated Grocery Checklist sheet for [dateKey].
Future<void> showGroceryChecklistSheet(
  BuildContext context, {
  required String dateKey,
}) {
  AscentHaptics.selectionClick();
  return showAscentSheet<void>(
    context: context,
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    builder: (_) => GroceryChecklistSheet(dateKey: dateKey),
  );
}

class GroceryChecklistSheet extends ConsumerStatefulWidget {
  const GroceryChecklistSheet({super.key, required this.dateKey});
  final String dateKey;

  @override
  ConsumerState<GroceryChecklistSheet> createState() =>
      _GroceryChecklistSheetState();
}

class _GroceryChecklistSheetState extends ConsumerState<GroceryChecklistSheet> {
  final _addCtrl = TextEditingController();

  @override
  void dispose() {
    _addCtrl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final v = _addCtrl.text.trim();
    if (v.isEmpty) return;
    await ref
        .read(groceryChecklistProvider(widget.dateKey).notifier)
        .addManual(v);
    _addCtrl.clear();
    AscentHaptics.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = ref.watch(groceryChecklistProvider(widget.dateKey));
    final done = items.where((i) => i.checked).length;

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Grocery checklist',
                      style: AscentTextStyles.section.copyWith(
                        color: t.label,
                        fontSize: 20,
                      ),
                    ),
                    Text(
                      items.isEmpty
                          ? 'Auto-fills from planned meal ingredients.'
                          : '$done of ${items.length} picked up',
                      style: AscentTextStyles.caption.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: Icon(AppIcons.close, color: t.labelSecondary),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _addCtrl,
                  hintText: 'Add an item (e.g. Milk, herbs)',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _add(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Add item',
                onPressed: _add,
                icon: Icon(AppIcons.addCircleOutline, color: t.action),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Add ingredients while planning any meal and they appear here automatically.',
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.separator),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: t.separator),
                    InkWell(
                      onTap: () => ref
                          .read(
                            groceryChecklistProvider(widget.dateKey).notifier,
                          )
                          .toggle(i),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                        child: Row(
                          children: [
                            AscentTick(done: items[i].checked, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    items[i].name,
                                    style: AscentTextStyles.label.copyWith(
                                      color: items[i].checked
                                          ? t.labelTertiary
                                          : t.label,
                                      decoration: items[i].checked
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  if (items[i].fromMeal != null)
                                    Text(
                                      items[i].fromMeal!,
                                      style: AscentTextStyles.caption.copyWith(
                                        color: t.labelTertiary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove',
                              icon: Icon(
                                AppIcons.close,
                                size: 16,
                                color: t.labelTertiary,
                              ),
                              onPressed: () => ref
                                  .read(
                                    groceryChecklistProvider(
                                      widget.dateKey,
                                    ).notifier,
                                  )
                                  .removeAt(i),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
