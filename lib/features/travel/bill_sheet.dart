import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/form_step.dart';
import 'travel_ui.dart';

/// Adds a bill: how much, what for, who paid, who shares it. Only the
/// amount is needed; you paid and everyone shares by default.
Future<void> showBillSheet(
  BuildContext context, {
  String? tripId,
  String? visitId,
  String title = '',
}) => showAscentSheet<void>(
  context: context,
  fullScreen: true,
  builder: (_) => BillSheet(tripId: tripId, visitId: visitId, title: title),
);

class BillSheet extends ConsumerStatefulWidget {
  const BillSheet({super.key, this.tripId, this.visitId, this.title = ''});
  final String? tripId, visitId;
  final String title;

  @override
  ConsumerState<BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends ConsumerState<BillSheet> {
  final _amount = TextEditingController();
  late final TextEditingController _title;
  String? _paidBy;
  Set<String>? _shared;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.title);
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    super.dispose();
  }

  double? get _value =>
      double.tryParse(_amount.text.replaceAll(RegExp(r'[₹,\s]'), ''));

  Future<void> _save(TripView? trip) async {
    final amount = _value;
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter how much it was, e.g. 1200.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final travel = ref.read(travelServiceProvider);
    try {
      final id = await travel.addBill(
        tripId: widget.tripId,
        visitId: widget.visitId,
        title: _title.text.trim().isEmpty ? 'Bill' : _title.text,
        amount: amount,
        paidBy: _paidBy ?? trip?.me?.id,
        sharedWith: _shared?.toList(),
      );
      HapticFeedback.lightImpact();
      if (widget.visitId != null) await travel.settleVisit(widget.visitId!);
      if (!mounted) return;
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      if (root.mounted) {
        AscentSnackBar.undo(
          root,
          message: 'Bill added: ${rupees(amount)}',
          onUndo: () => travel.deleteBill(id),
        );
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = t.money;
    final trip = widget.tripId == null
        ? null
        : ref.watch(tripProvider(widget.tripId!)).value;
    final people = trip?.people ?? const [];
    final shared = _shared ?? people.map((p) => p.id).toSet();
    final payer = _paidBy ?? trip?.me?.id;
    final each = _value == null || shared.isEmpty
        ? null
        : splitEqually(_value!, shared.length).first;
    final payerName = trip?.nameOf(payer) ?? 'You';
    final what = _title.text.trim().isEmpty ? 'This bill' : _title.text.trim();
    final summary = _value == null
        ? 'Enter the amount above to see how it splits.'
        : people.length > 1
        ? '$what: ${rupees(_value)} paid by $payerName, '
              '${each == null ? 'not split' : '${rupees(each)} each for ${shared.length} ${shared.length == 1 ? 'person' : 'people'}'}. '
              'Settle up shows who pays whom.'
        : '$what: ${rupees(_value)}, saved to ${trip?.trip.name ?? 'this place'}.';
    return SingleChildScrollView(
      primary: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        0,
        AppSpace.s16,
        AppSpace.s24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AscentButton.ghost(
                label: 'Cancel',
                compact: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Text(
                  'Add bill',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.section.copyWith(color: t.label),
                ),
              ),
              const SizedBox(width: 72),
            ],
          ),
          FormStep(number: 1, title: 'How much was it?', color: tint),
          AppTextField(
            key: const ValueKey('bill_amount'),
            controller: _amount,
            autofocus: true,
            hintText: '₹ e.g. 1200',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            style: AscentTextStyles.tabular(
              AscentTextStyles.pageTitle,
            ).copyWith(color: t.label),
            onChanged: (_) => setState(() => _error = null),
          ),
          FormStep(number: 2, title: 'What was it for?', color: tint),
          AppTextField(
            key: const ValueKey('bill_title'),
            controller: _title,
            hintText: 'e.g. Dinner',
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.s8),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
          if (people.length > 1) ...[
            FormStep(number: 3, title: 'Who paid?', color: tint),
            Wrap(
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                for (final p in people)
                  AppChip(
                    key: ValueKey('bill_payer_${p.name}'),
                    label: p.name,
                    isSelected: payer == p.id,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _paidBy = p.id);
                    },
                  ),
              ],
            ),
            FormStep(
              number: 4,
              title: 'Split with',
              hint: 'Split equally between the people ticked.',
              color: tint,
            ),
            Wrap(
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                for (final p in people)
                  AppChip(
                    key: ValueKey('bill_share_${p.name}'),
                    label: p.name,
                    icon: shared.contains(p.id) ? AppIcons.check : null,
                    isSelected: shared.contains(p.id),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final next = {...shared};
                      if (!next.remove(p.id)) next.add(p.id);
                      setState(() => _shared = next);
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.s20),
          FormSummary(
            key: const ValueKey('bill_summary'),
            color: tint,
            text: summary,
          ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            key: const ValueKey('bill_save'),
            label: 'Save bill',
            expanded: true,
            loading: _saving,
            onPressed: () => _save(trip),
          ),
        ],
      ),
    );
  }
}
