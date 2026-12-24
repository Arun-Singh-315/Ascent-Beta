import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/color_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/finance/fin_dispute.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import 'money_activity.dart' show categoryIcon;

/// Lean, zero-chip-wall category picker shared by Add Payment and
/// "Did you make this payment?" confirmation:
/// - Shows 3 starter defaults (`Food`, `Travel`, `Bills`) + `Medical` +
///   user's saved custom categories.
/// - Includes a prominent manual `+ Create category` input so users can add
///   anything (`Gym`, `Pets`, `Subscriptions`) and reuse it everywhere.
Future<String?> showMoneyCategoryPicker(
  BuildContext context, {
  String? current,
}) => showAscentCenteredForm<String>(
  context: context,
  maxWidth: 400,
  builder: (_) => _MoneyCategoryPicker(current: current),
);

class _MoneyCategoryPicker extends ConsumerStatefulWidget {
  const _MoneyCategoryPicker({this.current});
  final String? current;

  @override
  ConsumerState<_MoneyCategoryPicker> createState() =>
      _MoneyCategoryPickerState();
}

class _MoneyCategoryPickerState extends ConsumerState<_MoneyCategoryPicker> {
  final _ctrl = TextEditingController();
  bool _showAll = false;

  static final _builtInExtra = [
    for (final c in FinCategory.all)
      if (!const {
        FinCategory.income,
        FinCategory.refunds,
        FinCategory.transfers,
        FinCategory.investments,
        FinCategory.cash,
      }.contains(c))
        c,
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final added = await ref
        .read(customMoneyCategoriesProvider.notifier)
        .add(_ctrl.text);
    if (added == null || !mounted) return;
    AscentHaptics.selectionClick();
    Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final custom = ref.watch(customMoneyCategoriesProvider);
    final options = <String>[
      ...moneyStarterCategories,
      FinCategory.health,
      for (final c in custom)
        if (!moneyStarterCategories.contains(c) && c != FinCategory.health) c,
      if (widget.current != null &&
          widget.current!.isNotEmpty &&
          widget.current != FinCategory.other &&
          !moneyStarterCategories.contains(widget.current) &&
          widget.current != FinCategory.health &&
          !custom.contains(widget.current))
        widget.current!,
      if (_showAll)
        for (final c in _builtInExtra)
          if (!moneyStarterCategories.contains(c) &&
              c != FinCategory.health &&
              !custom.contains(c) &&
              c != widget.current)
            c,
    ];

    return Material(
      color: context.elevatedSurface,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Choose category',
                    style: AscentTextStyles.section.copyWith(color: t.label),
                  ),
                ),
                AscentButton.icon(
                  icon: AppIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
              decoration: BoxDecoration(
                color: t.recessed,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.separator),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('money_cat_create_input'),
                      controller: _ctrl,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _create(),
                      style: AscentTextStyles.row.copyWith(color: t.label),
                      decoration: InputDecoration(
                        hintText: 'Create category (e.g. Medical, Gym)',
                        hintStyle: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                        ),
                        isDense: true,
                        filled: false,
                        fillColor: Colors.transparent,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AscentButton.secondary(
                    key: const ValueKey('money_cat_create_btn'),
                    label: 'Add',
                    compact: true,
                    onPressed: _create,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) Divider(height: 1, color: t.separator),
              InkWell(
                key: ValueKey('money_cat_option_${options[i]}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  AscentHaptics.selectionClick();
                  Navigator.of(context).pop(options[i]);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 4,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        categoryIcon(options[i]),
                        size: 18,
                        color: widget.current == options[i]
                            ? t.action
                            : t.labelSecondary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          options[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.row.copyWith(
                            color: widget.current == options[i]
                                ? t.action
                                : t.label,
                            fontWeight: widget.current == options[i]
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (widget.current == options[i])
                        Icon(AppIcons.check, size: 18, color: t.action),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: AscentButton.ghost(
                key: const ValueKey('money_cat_toggle_all'),
                label: _showAll ? 'Show fewer' : 'Show all categories',
                compact: true,
                onPressed: () => setState(() => _showAll = !_showAll),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
