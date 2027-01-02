import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/glass_theme.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../utils/market_price_helper.dart';

/// Result from the 1-tap inline price prompt on a Mindspace list item.
typedef MarketPriceResult = ({double? price, bool? setDone});

/// Opens a fast numeric prompt to record (or clear) an item's `₹` price.
///
/// When [isDone] is `false`, offers both `Save price` and `Cross off` so a
/// shopper can price and cross off an item in a single step.
Future<MarketPriceResult?> showMarketPriceDialog(
  BuildContext context, {
  required String itemLabel,
  required double? initialPrice,
  required bool isDone,
}) {
  return showModalBottomSheet<MarketPriceResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MarketPriceSheet(
      itemLabel: itemLabel,
      initialPrice: initialPrice,
      isDone: isDone,
    ),
  );
}

class _MarketPriceSheet extends StatefulWidget {
  const _MarketPriceSheet({
    required this.itemLabel,
    required this.initialPrice,
    required this.isDone,
  });

  final String itemLabel;
  final double? initialPrice;
  final bool isDone;

  @override
  State<_MarketPriceSheet> createState() => _MarketPriceSheetState();
}

class _MarketPriceSheetState extends State<_MarketPriceSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialPrice == null
        ? ''
        : (widget.initialPrice! == widget.initialPrice!.roundToDouble()
              ? widget.initialPrice!.round().toString()
              : widget.initialPrice!.toStringAsFixed(2)),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? _readPrice() {
    final cleaned = _controller.text.replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || !value.isFinite || value < 0) return null;
    return value;
  }

  void _nudge(int delta) {
    AscentHaptics.selectionClick();
    final next = (_readPrice() ?? 0) + delta;
    final text = next == next.roundToDouble()
        ? next.round().toString()
        : next.toStringAsFixed(2);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  void _submit({bool? setDone}) {
    AscentHaptics.lightImpact();
    Navigator.of(context).pop((price: _readPrice(), setDone: setDone));
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final t = context.tokens;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final hasValue = _controller.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 12),
      child: Material(
        color: g.elevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: g.edge),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: g.edge,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.itemLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: g.ink,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (widget.initialPrice != null)
                    TextButton(
                      key: const ValueKey('market_price_clear'),
                      onPressed: () {
                        AscentHaptics.selectionClick();
                        Navigator.of(context).pop((price: null, setDone: null));
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: t.labelSecondary,
                        minimumSize: const Size(44, 40),
                      ),
                      child: const Text('Clear'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('market_price_field'),
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                ],
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) =>
                    _submit(setDone: widget.isDone ? null : true),
                style: AscentTextStyles.cardTitle.copyWith(
                  color: g.ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  prefixText: '₹ ',
                  prefixStyle: AscentTextStyles.cardTitle.copyWith(
                    color: t.action,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                  hintText: '0',
                  hintStyle: AscentTextStyles.cardTitle.copyWith(
                    color: g.inkMuted,
                    fontSize: 22,
                  ),
                  filled: true,
                  fillColor: g.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: g.edge),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: g.edge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: t.action, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final step in const [10, 20, 50, 100])
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _nudge(step),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: g.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: g.edge),
                        ),
                        child: Text(
                          '+₹$step',
                          style: AscentTextStyles.meta.copyWith(
                            color: g.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (!widget.isDone) ...[
                    Expanded(
                      child: AscentButton.secondary(
                        key: const ValueKey('market_price_save_only'),
                        label: hasValue ? 'Save ₹' : 'Save',
                        compact: true,
                        onPressed: () => _submit(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AscentButton.primary(
                        key: const ValueKey('market_price_cross_off'),
                        label: 'Cross off',
                        icon: AppIcons.check,
                        compact: true,
                        onPressed: () => _submit(setDone: true),
                      ),
                    ),
                  ] else
                    Expanded(
                      child: AscentButton.primary(
                        key: const ValueKey('market_price_save_done'),
                        label: 'Save price',
                        icon: AppIcons.check,
                        compact: true,
                        onPressed: () => _submit(),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a fast multi-line composer that creates a clean checkable shopping list.
Future<String?> showQuickShoppingListSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _QuickShoppingListSheet(),
  );
}

class _QuickShoppingListSheet extends StatefulWidget {
  const _QuickShoppingListSheet();

  @override
  State<_QuickShoppingListSheet> createState() =>
      _QuickShoppingListSheetState();
}

class _QuickShoppingListSheetState extends State<_QuickShoppingListSheet> {
  final _title = TextEditingController();
  final _items = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _items.dispose();
    super.dispose();
  }

  String _previewChecklist() {
    final converted = MarketPriceHelper.convertToChecklist(_items.text);
    final header = _title.text.trim();
    if (converted.isEmpty) return '';
    if (header.isEmpty) return converted;
    final cleanHeader = header.endsWith(':') ? header : '$header:';
    return '$cleanHeader\n$converted';
  }

  int _itemCount() {
    final converted = MarketPriceHelper.convertToChecklist(_items.text);
    if (converted.isEmpty) return 0;
    return converted
        .split('\n')
        .where((l) => l.trimLeft().startsWith('☐'))
        .length;
  }

  void _save() {
    final result = _previewChecklist();
    if (result.isEmpty) return;
    AscentHaptics.mediumImpact();
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final t = context.tokens;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final count = _itemCount();

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 12),
      child: Material(
        color: g.elevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: g.edge),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: g.edge,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(AppIcons.shoppingBag, size: 19, color: t.action),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Market list',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: g.ink,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  if (count > 0)
                    Text(
                      '$count ${count == 1 ? 'item' : 'items'}',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('market_list_title'),
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                style: AscentTextStyles.bodyMedium.copyWith(
                  color: g.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: 'Title (optional), e.g. City market',
                  hintStyle: AscentTextStyles.bodyMedium.copyWith(
                    color: g.inkMuted,
                    fontSize: 13.5,
                  ),
                  filled: true,
                  fillColor: g.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: g.edge),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: g.edge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: t.action, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('market_list_items'),
                controller: _items,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                style: AscentTextStyles.bodyMedium.copyWith(
                  color: g.ink,
                  fontSize: 14,
                  height: 1.35,
                ),
                decoration: InputDecoration(
                  hintText:
                      'One item per line (or comma-separated)\nTomatoes\nMilk\nBread\nEggs',
                  hintStyle: AscentTextStyles.bodyMedium.copyWith(
                    color: g.inkMuted,
                    fontSize: 13,
                    height: 1.35,
                  ),
                  filled: true,
                  fillColor: g.surface,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: g.edge),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: g.edge),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: t.action, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Tap circles while shopping to cross off and add ₹ prices.',
                style: AscentTextStyles.meta.copyWith(
                  color: g.inkSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              AscentButton.primary(
                key: const ValueKey('market_list_create'),
                label: count > 0 ? 'Add $count items to Today' : 'Add list',
                icon: AppIcons.check,
                compact: true,
                onPressed: count > 0 ? _save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fast 1-line prompt to append a forgotten item to an existing checklist card.
Future<String?> showQuickAddMarketItemSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _QuickAddMarketItemSheet(),
  );
}

class _QuickAddMarketItemSheet extends StatefulWidget {
  const _QuickAddMarketItemSheet();

  @override
  State<_QuickAddMarketItemSheet> createState() =>
      _QuickAddMarketItemSheetState();
}

class _QuickAddMarketItemSheetState extends State<_QuickAddMarketItemSheet> {
  final _item = TextEditingController();

  @override
  void dispose() {
    _item.dispose();
    super.dispose();
  }

  void _save() {
    final text = _item.text.trim();
    if (text.isEmpty) return;
    AscentHaptics.selectionClick();
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final t = context.tokens;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final canSave = _item.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 12),
      child: Material(
        color: g.elevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: g.edge),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('market_quick_add_field'),
                  controller: _item,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                  style: AscentTextStyles.bodyMedium.copyWith(
                    color: g.ink,
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Add item, e.g. Coriander',
                    hintStyle: AscentTextStyles.bodyMedium.copyWith(
                      color: g.inkMuted,
                      fontSize: 13.5,
                    ),
                    filled: true,
                    fillColor: g.surface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: g.edge),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: t.action, width: 1.4),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AscentButton.primary(
                key: const ValueKey('market_quick_add_save'),
                label: 'Add',
                compact: true,
                onPressed: canSave ? _save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
