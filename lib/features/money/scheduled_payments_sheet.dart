import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/finance/scheduled_payment.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// Opens the clean, chip-free centered form to add or edit a scheduled payment
/// (SIP, Credit card bill, Pay someone, Bill, or EMI) with upfront Delete + Undo.
Future<void> showScheduledPaymentSheet(
  BuildContext context, {
  ScheduledPayment? editing,
  ScheduledPaymentKind? initialKind,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) =>
      _ScheduledPaymentSheet(editing: editing, initialKind: initialKind),
);

IconData scheduledKindIcon(ScheduledPaymentKind kind) => switch (kind) {
  ScheduledPaymentKind.sip => AppIcons.insights,
  ScheduledPaymentKind.creditCard => AppIcons.creditCard,
  ScheduledPaymentKind.paySomeone => AppIcons.personOutline,
  ScheduledPaymentKind.emi => AppIcons.repeat,
  ScheduledPaymentKind.bill => AppIcons.receiptLong,
};

Color scheduledKindColor(BuildContext context, ScheduledPaymentKind kind) {
  final t = context.tokens;
  return switch (kind) {
    ScheduledPaymentKind.sip => t.money,
    ScheduledPaymentKind.creditCard => t.warning,
    ScheduledPaymentKind.paySomeone => t.action,
    ScheduledPaymentKind.emi => t.focus,
    ScheduledPaymentKind.bill => t.labelSecondary,
  };
}

String _placeholderFor(ScheduledPaymentKind kind) => switch (kind) {
  ScheduledPaymentKind.sip => 'e.g. Index Fund SIP',
  ScheduledPaymentKind.creditCard => 'e.g. Rewards Credit Card',
  ScheduledPaymentKind.paySomeone => 'e.g. Rent / Friend name',
  ScheduledPaymentKind.emi => 'e.g. Bike or home EMI',
  ScheduledPaymentKind.bill => 'e.g. Broadband / Electricity',
};

String _remindLabel(int days) => switch (days) {
  0 => 'On due day',
  1 => '1 day before',
  _ => '$days days before',
};

class _ScheduledPaymentSheet extends ConsumerStatefulWidget {
  const _ScheduledPaymentSheet({this.editing, this.initialKind});
  final ScheduledPayment? editing;
  final ScheduledPaymentKind? initialKind;

  @override
  ConsumerState<_ScheduledPaymentSheet> createState() =>
      _ScheduledPaymentSheetState();
}

class _ScheduledPaymentSheetState
    extends ConsumerState<_ScheduledPaymentSheet> {
  late final _title = TextEditingController(text: widget.editing?.title ?? '');
  late final _amount = TextEditingController(
    text: widget.editing != null && widget.editing!.amountMinor > 0
        ? (widget.editing!.amountMinor / 100).toStringAsFixed(
            widget.editing!.amountMinor % 100 == 0 ? 0 : 2,
          )
        : '',
  );
  late final _note = TextEditingController(text: widget.editing?.note ?? '');

  late ScheduledPaymentKind _kind =
      widget.editing?.kind ?? widget.initialKind ?? ScheduledPaymentKind.sip;
  late ScheduledRepeat _repeat =
      widget.editing?.repeat ??
      (_kind == ScheduledPaymentKind.paySomeone
          ? ScheduledRepeat.once
          : ScheduledRepeat.monthly);
  late DateTime _dueDate = widget.editing?.dueDay ?? _defaultDueDate(_kind);
  late int _remindDays = widget.editing?.remindDaysBefore ?? 1;
  String? _error;
  bool _saving = false;

  static DateTime _defaultDueDate(ScheduledPaymentKind kind) {
    final now = DateTime.now();
    if (kind == ScheduledPaymentKind.paySomeone) {
      return DateTime(now.year, now.month, now.day + 1);
    }
    final thisMonth = DateTime(now.year, now.month, 10);
    if (thisMonth.isAfter(now)) return thisMonth;
    return DateTime(now.year, now.month + 1, 10);
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickKind() async {
    final picked = await showAscentActionMenu<ScheduledPaymentKind>(
      context: context,
      title: 'Payment type',
      actions: [
        for (final k in ScheduledPaymentKind.values)
          AscentAction(k, k.label, scheduledKindIcon(k)),
      ],
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _kind = picked;
      if (widget.editing == null && picked == ScheduledPaymentKind.paySomeone) {
        _repeat = ScheduledRepeat.once;
      } else if (widget.editing == null &&
          _repeat == ScheduledRepeat.once &&
          picked != ScheduledPaymentKind.paySomeone) {
        _repeat = ScheduledRepeat.monthly;
      }
    });
  }

  Future<void> _pickDate() async {
    AscentHaptics.selectionClick();
    final now = DateTime.now();
    final picked = await showAscentDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (picked != null && mounted) {
      setState(
        () => _dueDate = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _pickRepeat() async {
    final picked = await showAscentActionMenu<ScheduledRepeat>(
      context: context,
      title: 'Repeat schedule',
      actions: [
        for (final r in ScheduledRepeat.values)
          AscentAction(r, r.label, AppIcons.repeat),
      ],
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() => _repeat = picked);
  }

  Future<void> _pickRemindLead() async {
    final picked = await showAscentActionMenu<int>(
      context: context,
      title: 'Remind me',
      actions: const [
        AscentAction(0, 'On due day', AppIcons.notificationsActive),
        AscentAction(1, '1 day before', AppIcons.notificationsActive),
        AscentAction(2, '2 days before', AppIcons.notificationsActive),
        AscentAction(3, '3 days before', AppIcons.notificationsActive),
        AscentAction(7, '1 week before', AppIcons.notificationsActive),
      ],
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() => _remindDays = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _title.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for this payment.');
      return;
    }
    final rawAmt = double.tryParse(_amount.text.trim());
    if (rawAmt == null || rawAmt <= 0 || rawAmt > 100000000) {
      setState(() => _error = 'Enter a valid amount in ₹.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final notifier = ref.read(scheduledPaymentsProvider.notifier);
    final amountMinor = (rawAmt * 100).round();
    final editing = widget.editing;
    if (editing == null) {
      await notifier.add(
        title: name,
        kind: _kind,
        amountMinor: amountMinor,
        dueDate: _dueDate,
        repeat: _repeat,
        remindDaysBefore: _remindDays,
        note: _note.text.trim(),
      );
    } else {
      await notifier.updateItem(
        editing.copyWith(
          title: name,
          kind: _kind,
          amountMinor: amountMinor,
          dueDate: _dueDate,
          repeat: _repeat,
          remindDaysBefore: _remindDays,
          note: _note.text.trim(),
        ),
      );
    }
    if (!mounted) return;
    AscentHaptics.lightImpact();
    Navigator.of(context).pop();
    AscentSnackBar.show(
      context,
      message: editing == null
          ? '$name scheduled · reminder set'
          : '$name updated',
    );
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null) return;
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Delete "${editing.title}"?',
      content: 'Removes this scheduled payment and its reminder.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    final notifier = ref.read(scheduledPaymentsProvider.notifier);
    final removed = await notifier.deleteItem(editing.id);
    if (!mounted) return;
    AscentHaptics.mediumImpact();
    Navigator.of(context).pop();
    if (removed != null) {
      AscentSnackBar.undo(
        context,
        message: 'Removed ${removed.title}',
        onUndo: () => notifier.restore(removed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final editing = widget.editing != null;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        MediaQuery.viewInsetsOf(context).bottom + AppSpace.s20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
                  editing ? 'Edit commitment' : 'Schedule payment',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.cardTitle.copyWith(color: t.label),
                ),
              ),
              AscentButton.primary(
                key: const ValueKey('scheduled_pay_save'),
                label: 'Save',
                compact: true,
                loading: _saving,
                onPressed: _save,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s16),
          AppTextField(
            key: const ValueKey('scheduled_pay_title'),
            controller: _title,
            labelText: _kind == ScheduledPaymentKind.paySomeone
                ? 'Person or reason'
                : 'Name',
            hintText: _placeholderFor(_kind),
            textCapitalization: TextCapitalization.words,
            autofocus: !editing,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            key: const ValueKey('scheduled_pay_amount'),
            controller: _amount,
            labelText: 'Amount (₹)',
            hintText: 'e.g. 5000',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
          const SizedBox(height: AppSpace.s16),
          // Clean Apple-Settings-style grouped selector rows (zero chip wall).
          Container(
            decoration: BoxDecoration(
              color: t.recessed.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _SelectRow(
                  key: const ValueKey('sched_row_kind'),
                  icon: scheduledKindIcon(_kind),
                  iconColor: scheduledKindColor(context, _kind),
                  label: 'Type',
                  value: _kind.label,
                  onTap: _pickKind,
                ),
                Divider(
                  height: 1,
                  indent: 42,
                  color: t.separator.withValues(alpha: 0.65),
                ),
                _SelectRow(
                  key: const ValueKey('sched_row_date'),
                  icon: AppIcons.calendarToday,
                  iconColor: t.action,
                  label: 'Due date',
                  value: DateFormat('EEE, d MMM yyyy').format(_dueDate),
                  onTap: _pickDate,
                ),
                Divider(
                  height: 1,
                  indent: 42,
                  color: t.separator.withValues(alpha: 0.65),
                ),
                _SelectRow(
                  key: const ValueKey('sched_row_repeat'),
                  icon: AppIcons.repeat,
                  iconColor: t.labelSecondary,
                  label: 'Repeat',
                  value: _repeat.label,
                  onTap: _pickRepeat,
                ),
                Divider(
                  height: 1,
                  indent: 42,
                  color: t.separator.withValues(alpha: 0.65),
                ),
                _SelectRow(
                  key: const ValueKey('sched_row_remind'),
                  icon: AppIcons.notificationsActive,
                  iconColor: t.labelSecondary,
                  label: 'Remind me',
                  value: _remindLabel(_remindDays),
                  onTap: _pickRemindLead,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s14),
          AppTextField(
            controller: _note,
            labelText: 'Note (optional)',
            hintText: 'e.g. Auto-debit account or reference',
          ),
          if (editing) ...[
            const SizedBox(height: AppSpace.s16),
            AscentButton.destructive(
              label: 'Delete payment',
              icon: AppIcons.deleteOutline,
              expanded: true,
              onPressed: _delete,
            ),
          ],
        ],
      ),
    );
  }
}

class _SelectRow extends StatelessWidget {
  const _SelectRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AscentTextStyles.row.copyWith(
                    color: t.labelSecondary,
                    fontSize: 14.5,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AscentTextStyles.label.copyWith(
                    color: t.label,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(AppIcons.expandMore, size: 16, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
