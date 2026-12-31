import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/finance/people_ledger.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// Opens the clean, chip-free sheet to add or edit a Lent / Borrowed entry.
/// Includes live person typeahead suggestions shown ONLY while typing.
Future<void> showPeopleLedgerSheet(
  BuildContext context, {
  LedgerEntry? editing,
  LedgerDirection? initialDirection,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) =>
      _PeopleLedgerSheet(editing: editing, initialDirection: initialDirection),
);

/// Optional partial-settlement prompt for an existing ledger entry.
Future<void> showLedgerSettleSheet(
  BuildContext context,
  WidgetRef ref,
  LedgerEntry entry,
) async {
  final ctrl = TextEditingController(
    text: (entry.remainingMinor / 100).toStringAsFixed(
      entry.remainingMinor % 100 == 0 ? 0 : 2,
    ),
  );
  await showAscentSheet<void>(
    context: context,
    builder: (ctx) {
      final t = ctx.tokens;
      String? err;
      return StatefulBuilder(
        builder: (ctx, setLocal) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s8,
            AppSpace.s16,
            MediaQuery.viewInsetsOf(ctx).bottom + AppSpace.s24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                entry.direction == LedgerDirection.lent
                    ? 'Received from ${entry.person}'
                    : 'Paid to ${entry.person}',
                style: AscentTextStyles.cardTitle.copyWith(
                  color: t.label,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Open balance: ₹${(entry.remainingMinor / 100).toStringAsFixed(entry.remainingMinor % 100 == 0 ? 0 : 2)}',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: AppSpace.s12),
              AppTextField(
                controller: ctrl,
                autofocus: true,
                labelText: 'Amount settled (₹)',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (err != null) setLocal(() => err = null);
                },
              ),
              if (err != null) ...[
                const SizedBox(height: 6),
                Text(
                  err!,
                  style: AscentTextStyles.meta.copyWith(color: t.danger),
                ),
              ],
              const SizedBox(height: AppSpace.s14),
              AscentButton.primary(
                label: 'Record settlement',
                expanded: true,
                onPressed: () async {
                  final raw = double.tryParse(ctrl.text.trim());
                  if (raw == null || !raw.isFinite || raw <= 0) {
                    setLocal(() => err = 'Enter a positive amount.');
                    return;
                  }
                  final minor = (raw * 100).round();
                  final before = await ref
                      .read(peopleLedgerProvider.notifier)
                      .settle(entry.id, amountMinor: minor);
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  if (before != null) {
                    AscentSnackBar.undo(
                      context,
                      message: minor >= before.remainingMinor
                          ? '${entry.person} marked settled.'
                          : 'Partial payment saved.',
                      onUndo: () => ref
                          .read(peopleLedgerProvider.notifier)
                          .restore(before),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      );
    },
  );
  ctrl.dispose();
}

class _PeopleLedgerSheet extends ConsumerStatefulWidget {
  const _PeopleLedgerSheet({this.editing, this.initialDirection});
  final LedgerEntry? editing;
  final LedgerDirection? initialDirection;

  @override
  ConsumerState<_PeopleLedgerSheet> createState() => _PeopleLedgerSheetState();
}

class _PeopleLedgerSheetState extends ConsumerState<_PeopleLedgerSheet> {
  late final _person = TextEditingController(
    text: widget.editing?.person ?? '',
  );
  late final _amount = TextEditingController(
    text: widget.editing != null
        ? (widget.editing!.amountMinor / 100).toStringAsFixed(
            widget.editing!.amountMinor % 100 == 0 ? 0 : 2,
          )
        : '',
  );
  late final _note = TextEditingController(text: widget.editing?.note ?? '');

  late LedgerDirection _direction =
      widget.editing?.direction ??
      widget.initialDirection ??
      LedgerDirection.lent;
  late DateTime? _dueDate = widget.editing?.dueDate;
  late int _remindDays = widget.editing?.remindDaysBefore ?? 1;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _person.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDirection() async {
    final picked = await showAscentActionMenu<LedgerDirection>(
      context: context,
      title: 'Entry type',
      actions: [
        for (final d in LedgerDirection.values)
          AscentAction(
            d,
            d.label,
            d == LedgerDirection.lent
                ? AppIcons.arrowDownward
                : AppIcons.arrowUpward,
          ),
      ],
    );
    if (picked == null) return;
    setState(() => _direction = picked);
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final picked = await showAscentDatePicker(
      context: context,
      initialDate: _dueDate ?? now.add(const Duration(days: 7)),
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (picked == null) return;
    setState(() => _dueDate = picked);
  }

  Future<void> _pickRemind() async {
    final picked = await showAscentActionMenu<int>(
      context: context,
      title: 'Remind me',
      actions: [
        for (final d in const [0, 1, 2, 3, 7])
          AscentAction(d, switch (d) {
            0 => 'On due day',
            1 => '1 day before',
            _ => '$d days before',
          }, AppIcons.notificationsActive),
      ],
    );
    if (picked == null) return;
    setState(() => _remindDays = picked);
  }

  Future<void> _save() async {
    final name = _person.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter a name.');
      return;
    }
    final amountVal = double.tryParse(_amount.text.trim());
    if (amountVal == null || !amountVal.isFinite || amountVal <= 0) {
      setState(() => _error = 'Enter a valid amount.');
      return;
    }
    if (amountVal > 100000000) {
      setState(() => _error = 'Amount is too large.');
      return;
    }
    final minor = (amountVal * 100).round();
    setState(() {
      _saving = true;
      _error = null;
    });
    final notifier = ref.read(peopleLedgerProvider.notifier);
    if (widget.editing != null) {
      await notifier.update(
        widget.editing!.copyWith(
          person: name,
          direction: _direction,
          amountMinor: minor,
          settledMinor: widget.editing!.settledMinor.clamp(0, minor),
          note: _note.text.trim(),
          dueDate: _dueDate,
          clearDueDate: _dueDate == null,
          remindDaysBefore: _remindDays,
        ),
      );
    } else {
      await notifier.add(
        person: name,
        direction: _direction,
        amountMinor: minor,
        note: _note.text.trim(),
        dueDate: _dueDate,
        remindDaysBefore: _remindDays,
      );
    }
    AscentHaptics.selectionClick();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final e = widget.editing;
    if (e == null) return;
    final ok =
        await AscentDialog.confirm(
          context: context,
          title: 'Delete entry?',
          content: 'Remove ${e.person} from your lent & borrowed list.',
          confirmLabel: 'Delete',
          isDestructive: true,
        ) ??
        false;
    if (!ok || !mounted) return;
    final removed = await ref.read(peopleLedgerProvider.notifier).delete(e.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (removed != null) {
      AscentSnackBar.undo(
        context,
        message: 'Entry deleted.',
        onUndo: () => ref.read(peopleLedgerProvider.notifier).restore(removed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final existingPeople = knownLedgerPeople(ref.watch(peopleLedgerProvider));
    final q = _person.text.trim().toLowerCase();
    final matches = q.isEmpty
        ? const <String>[]
        : existingPeople
              .where((p) => p.toLowerCase().contains(q) && p.toLowerCase() != q)
              .take(4)
              .toList();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        MediaQuery.viewInsetsOf(context).bottom + AppSpace.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.editing == null ? 'Add split / IOU' : 'Edit entry',
            style: AscentTextStyles.cardTitle.copyWith(
              color: t.label,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            key: const ValueKey('ledger_person_input'),
            controller: _person,
            autofocus: widget.editing == null,
            textCapitalization: TextCapitalization.words,
            labelText: 'Person',
            hintText: 'Who is this with?',
            onChanged: (_) => setState(() => _error = null),
          ),
          // Live typeahead suggestions shown ONLY while typing.
          if (matches.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                color: t.recessed.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.separator),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < matches.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: t.separator),
                    InkWell(
                      onTap: () => setState(() {
                        _person.text = matches[i];
                        _person.selection = TextSelection.collapsed(
                          offset: matches[i].length,
                        );
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              AppIcons.personOutline,
                              size: 16,
                              color: t.labelSecondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                matches[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.body.copyWith(
                                  color: t.label,
                                ),
                              ),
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
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            key: const ValueKey('ledger_amount_input'),
            controller: _amount,
            labelText: 'Amount (₹)',
            hintText: 'e.g. 1200',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
          const SizedBox(height: AppSpace.s12),
          Container(
            decoration: BoxDecoration(
              color: t.recessed.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.separator),
            ),
            child: Column(
              children: [
                _LedgerRow(
                  label: 'Type',
                  value: _direction.label,
                  onTap: _pickDirection,
                ),
                Divider(height: 1, color: t.separator),
                _LedgerRow(
                  label: 'Due date',
                  value: _dueDate == null
                      ? 'Optional'
                      : DateFormat('d MMM yyyy').format(_dueDate!),
                  onTap: _pickDueDate,
                ),
                if (_dueDate != null) ...[
                  Divider(height: 1, color: t.separator),
                  _LedgerRow(
                    label: 'Remind me',
                    value: switch (_remindDays) {
                      0 => 'On due day',
                      1 => '1 day before',
                      _ => '$_remindDays days before',
                    },
                    onTap: _pickRemind,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            controller: _note,
            labelText: 'Note (optional)',
            hintText: 'e.g. Dinner split, cab fare',
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            key: const ValueKey('ledger_save_btn'),
            label: widget.editing == null ? 'Save entry' : 'Save changes',
            expanded: true,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
          if (widget.editing != null) ...[
            const SizedBox(height: AppSpace.s8),
            AscentButton.outlined(
              key: const ValueKey('ledger_delete_btn'),
              label: 'Delete entry',
              expanded: true,
              onPressed: _delete,
            ),
          ],
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.body.copyWith(
                    color: t.labelSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AscentTextStyles.body.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                AppIcons.keyboardArrowDown,
                size: 18,
                color: t.labelTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
