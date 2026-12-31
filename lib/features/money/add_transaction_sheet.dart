import 'package:ascent/core/services/haptics.dart';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:drift/drift.dart' as drift;
import 'money_activity.dart' show categoryIcon;
import 'money_category_picker.dart';
import 'money_format.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/finance/fin_merchants.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';

import '../../app/theme/color_tokens.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_dispute.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/providers/database_provider.dart';
import '../../core/validation/input_validators.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/actions/expense_actions.dart';
import '../../core/services/note_draft_binding.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_switch_row.dart';

class AddTransactionSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic>? initialData;
  final FinanceTransaction? transactionToEdit;
  final Future<void> Function(int)? onSaved;

  const AddTransactionSheet({
    super.key,
    this.initialData,
    this.transactionToEdit,
    this.onSaved,
  });

  static Future<String?> show(
    BuildContext context, {
    Map<String, dynamic>? initialData,
    FinanceTransaction? transactionToEdit,
    Future<void> Function(int)? onSaved,
  }) {
    return showAscentCenteredForm<String?>(
      context: context,
      barrierDismissible: false,
      maxWidth: 420,
      builder: (ctx) => Material(
        color: ctx.elevatedSurface,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: AddTransactionSheet(
          initialData: initialData,
          transactionToEdit: transactionToEdit,
          onSaved: onSaved,
        ),
      ),
    );
  }

  @override
  ConsumerState<AddTransactionSheet> createState() =>
      _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<AddTransactionSheet> {
  final _amountController = TextEditingController();
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();

  bool _more = false;
  String _type = 'expense';
  String _category = FinCategory.other;
  bool _categoryPicked = false;
  String _account = 'UPI';
  DateTime _date = DateTime.now();
  bool _isRecurring = false;
  bool _rememberRule = true;
  String? _selectedIntent;

  /// What a payment you made can be. Money moved between your own
  /// accounts, investments and cash withdrawals are found from bank
  /// messages, not typed here; income keeps its own category.
  static final _categories = [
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

  final List<String> _accounts = const [
    'UPI',
    'Cash',
    'Bank Account',
    'Credit Card',
  ];

  bool _saving = false;
  String _entryToken = 'expense-entry:${DateTime.now().microsecondsSinceEpoch}';
  String? _submittedArguments;
  final _drafts = <NoteDraftBinding>[];

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    if (widget.transactionToEdit != null) {
      final tx = widget.transactionToEdit!;
      _amountController.text = tx.amount.truncateToDouble() == tx.amount
          ? tx.amount.toInt().toString()
          : tx.amount.toString();
      _titleController.text = tx.title;
      _type = tx.type;
      _category = FinCategory.fromLegacy(tx.category);
      _categoryPicked = true;
      if (_accounts.contains(tx.account)) _account = tx.account;
      _date = tx.date;
      _isRecurring = tx.isRecurring;
      if (tx.notes != null) _notesController.text = visibleTxNote(tx.notes);
    } else if (widget.initialData == null) {
      _drafts.addAll([
        NoteDraftBinding(_amountController, prefs, 'expense_amount'),
        NoteDraftBinding(_titleController, prefs, 'expense_title'),
        NoteDraftBinding(_notesController, prefs, 'expense_notes'),
      ]);
    }
    if (widget.transactionToEdit == null &&
        widget.initialData == null &&
        (_amountController.text.isNotEmpty ||
            _titleController.text.isNotEmpty)) {
      try {
        final metadata =
            jsonDecode(prefs.getString('ascent_expense_entry_draft_v1') ?? '{}')
                as Map<String, dynamic>;
        if (metadata['token'] is String && metadata['arguments'] is String) {
          _entryToken = metadata['token'];
          _submittedArguments = metadata['arguments'];
          final fields =
              jsonDecode(_submittedArguments!) as Map<String, dynamic>;
          _date = DateTime.tryParse(fields['date']?.toString() ?? '') ?? _date;
          final c = FinCategory.fromLegacy('${fields['category'] ?? ''}');
          if (_categories.contains(c)) _category = c;
          if (_accounts.contains(fields['account'])) {
            _account = fields['account'];
          }
          if (fields['type'] == 'income') _type = 'income';
        }
      } catch (_) {}
    }
    if (widget.transactionToEdit == null && widget.initialData != null) {
      final data = widget.initialData!;
      if (data['amount'] != null) {
        _amountController.text = data['amount'].toString();
      }
      if (data['title'] != null) {
        _titleController.text = data['title'].toString();
      }
      final c = FinCategory.fromLegacy('${data['category'] ?? ''}');
      if (_categories.contains(c)) {
        _category = c;
        _categoryPicked = true;
      }
      if (data['account'] != null && _accounts.contains(data['account'])) {
        _account = data['account'].toString();
      }
      if (data['type'] == 'income' || data['type'] == 'expense') {
        _type = data['type'].toString();
      }
      if (data['notes'] != null && data['notes'].toString().trim().isNotEmpty) {
        _notesController.text = data['notes'].toString();
      }
    }
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    _amountController.dispose();
    _titleController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _onTitleChanged(String val) {
    // Quick smart detection from text if amount is empty
    if (_amountController.text.isEmpty) {
      final amountMatch = RegExp(
        r'(?:₹|rs\.?|inr)?\s*([0-9]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ).firstMatch(val);
      if (amountMatch != null) {
        final amt = amountMatch.group(1);
        if (amt != null) {
          _amountController.text = amt;
        }
      }
    }

    // Until the user picks one, the category follows what they type.
    if (!_categoryPicked) {
      setState(() => _category = guessCategory(val));
    }
  }

  Future<void> _saveTransaction() async {
    if (_saving) return;
    final amtErr = validateAmount(
      _amountController.text,
      field: 'Amount',
      min: 0.01,
      max: 100000000,
    );
    if (amtErr != null) {
      AscentSnackBar.error(context, message: amtErr);
      return;
    }
    final amount = parseMoneyInput(_amountController.text)!;
    if (_date.isAfter(DateTime.now().add(const Duration(days: 366)))) {
      AscentSnackBar.error(
        context,
        message: 'Transaction date cannot be more than 1 year in the future.',
      );
      return;
    }

    final title = _titleController.text.trim().isEmpty
        ? _category
        : _titleController.text.trim();

    if (title.length > 200) {
      AscentSnackBar.show(
        context,
        message: 'Use a description of 200 characters or fewer.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final noteParts = [
        if (_selectedIntent != null && _selectedIntent!.isNotEmpty)
          _selectedIntent!,
        if (_notesController.text.trim().isNotEmpty)
          _notesController.text.trim(),
      ];
      final combinedNotes = noteParts.isEmpty ? null : noteParts.join(' · ');

      if (widget.transactionToEdit != null) {
        await ref
            .read(financeDaoProvider)
            .updateTransaction(
              FinanceTransactionTableCompanion(
                id: drift.Value(widget.transactionToEdit!.id),
                title: drift.Value(title),
                amount: drift.Value(amount),
                date: drift.Value(_date),
                type: drift.Value(_type),
                category: drift.Value(
                  _type == 'income' ? FinCategory.income : _category,
                ),
                account: drift.Value(_account),
                notes: drift.Value(combinedNotes),
                isRecurring: drift.Value(_isRecurring),
              ),
            );
        if (_rememberRule &&
            (widget.transactionToEdit!.merchantKey != null ||
                title != widget.transactionToEdit!.title)) {
          try {
            final engine = await ref.read(finEngineProvider.future);
            await engine.rememberMerchant(
              widget.transactionToEdit!.id,
              name: title,
              category: _type == 'income' ? FinCategory.income : _category,
              applyPast: true,
            );
          } catch (_) {}
        }
        try {
          await widget.onSaved?.call(widget.transactionToEdit!.id);
        } catch (_) {}
        if (mounted) {
          if (Navigator.canPop(context)) {
            Navigator.pop(context);
          }
          AscentSnackBar.show(
            context,
            message: 'Updated ${inr(amount)} for $title',
            duration: const Duration(seconds: 2),
          );
        }
        return;
      }

      final arguments = jsonEncode({
        'title': title,
        'amount': amount,
        'date': _date.toIso8601String(),
        'type': _type,
        'category': _type == 'income' ? FinCategory.income : _category,
        'account': _account,
        'notes': combinedNotes,
        'isRecurring': _isRecurring,
      });
      if (_submittedArguments != null && _submittedArguments != arguments) {
        _entryToken = 'expense-entry:${DateTime.now().microsecondsSinceEpoch}';
      }
      final preferences = ref.read(sharedPreferencesProvider);
      if (!await preferences.setString(
        'ascent_expense_entry_draft_v1',
        jsonEncode({'token': _entryToken, 'arguments': arguments}),
      )) {
        throw StateError('Expense draft could not be protected');
      }
      _submittedArguments = arguments;
      final id = await ExpenseActions(ref.read(databaseProvider)).save(
        requestId: _entryToken,
        title: title,
        amount: amount,
        date: _date,
        type: _type,
        category: _type == 'income' ? FinCategory.income : _category,
        account: _account,
        notes: combinedNotes,
        isRecurring: _isRecurring,
      );
      // The record is now committed. Draft/check-in failures must never report a failed expense.
      try {
        _amountController.clear();
        _titleController.clear();
        _notesController.clear();
        for (final draft in _drafts) {
          await draft.flush();
        }
        await preferences.remove('ascent_expense_entry_draft_v1');
      } catch (_) {
        /* The saved receipt prevents a repeated draft from writing twice. */
      }
      try {
        await widget.onSaved?.call(id);
      } catch (_) {
        /* The transaction itself is already saved. */
      }
      if (mounted) {
        Navigator.pop(context);
        AscentSnackBar.show(
          context,
          message: 'Logged ${inr(amount)} for $title',
          duration: const Duration(seconds: 2),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        AscentSnackBar.show(
          context,
          message: 'Could not save. Your expense draft is still here.',
        );
      }
    }
  }

  /// Deletes the payment being edited, with Undo.
  Future<void> _delete() async {
    final tx = widget.transactionToEdit!;
    AscentHaptics.mediumImpact();
    final dao = ref.read(financeDaoProvider);
    await dao.deleteTransaction(tx.id);
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: '${tx.title} deleted',
      onUndo: () => dao.restoreTransaction(tx),
    );
    Navigator.pop(context, 'deleted');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final editing = widget.transactionToEdit != null;
    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    editing ? 'Edit payment' : 'Add a payment',
                    style: AscentTextStyles.section.copyWith(color: t.label),
                  ),
                ),
                if (editing)
                  AscentButton.destructive(
                    key: const ValueKey('money_edit_delete'),
                    compact: true,
                    icon: AppIcons.deleteOutline,
                    label: 'Delete',
                    onPressed: _saving ? null : _delete,
                  ),
                AscentButton.icon(
                  icon: AppIcons.close,
                  tooltip: 'Close',
                  onPressed: _saving ? null : () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            AscentSegmentedControl<String>(
              key: const ValueKey('money_add_type'),
              segments: const [
                AscentSegment(value: 'expense', label: 'Spent'),
                AscentSegment(value: 'income', label: 'Received'),
              ],
              selected: _type == 'income' ? 'income' : 'expense',
              enabled: !_saving,
              onChanged: (value) => setState(() => _type = value),
            ),
            const SizedBox(height: 14),
            AppTextField(
              key: const ValueKey('money_add_amount'),
              controller: _amountController,
              enabled: !_saving,
              autofocus: !editing,
              hintText: 'Amount, e.g. 250',
              prefixIcon: SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    '₹',
                    style: AscentTextStyles.value.copyWith(
                      color: t.labelSecondary,
                      fontSize: 18,
                    ),
                  ),
                ),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 10),
            AppTextField(
              key: const ValueKey('money_add_title'),
              controller: _titleController,
              enabled: !_saving,
              hintText: _type == 'income'
                  ? 'e.g. Salary, Rahul paid back'
                  : 'e.g. Lunch at Swiggy',
              textCapitalization: TextCapitalization.sentences,
              onChanged: _onTitleChanged,
            ),
            if (_type != 'income') ...[
              const SizedBox(height: 14),
              InkWell(
                key: const ValueKey('money_add_category_picker'),
                borderRadius: BorderRadius.circular(14),
                onTap: _saving
                    ? null
                    : () async {
                        final picked = await showMoneyCategoryPicker(
                          context,
                          current: _category,
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            _category = picked;
                            _categoryPicked = true;
                          });
                        }
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: t.recessed,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.separator),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        categoryIcon(_category),
                        size: 18,
                        color: t.labelSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Category',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelTertiary,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              _category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.row.copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        AppIcons.chevronRight,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                AppChip(
                  key: const ValueKey('money_add_date'),
                  label: _sameDay(_date, DateTime.now())
                      ? 'Today'
                      : DateFormat('d MMM').format(_date),
                  icon: AppIcons.calendarToday,
                  onTap: _saving ? null : _pickDate,
                ),
                AppChip(
                  key: const ValueKey('money_add_account'),
                  label: _account,
                  icon: AppIcons.accountBalanceWallet,
                  onTap: _saving ? null : _pickAccount,
                ),
                AppChip(
                  key: const ValueKey('money_add_more'),
                  label: _more ? 'Fewer details' : 'More details',
                  icon: AppIcons.notes,
                  isSelected: _more,
                  onTap: () => setState(() => _more = !_more),
                ),
              ],
            ),
            if (_more) ...[
              const SizedBox(height: 12),
              AppTextField(
                key: const ValueKey('money_add_note'),
                controller: _notesController,
                enabled: !_saving,
                hintText: 'Note, e.g. split with Rahul',
                maxLines: 3,
                minLines: 1,
              ),
              const SizedBox(height: 10),
              Text(
                'Why (optional)',
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final intent in const [
                    'Essential',
                    'Treat',
                    'Investment',
                    'Impulse',
                  ])
                    AppChip(
                      label: intent,
                      isSelected: _selectedIntent == intent,
                      onTap: _saving
                          ? null
                          : () => setState(
                              () => _selectedIntent = _selectedIntent == intent
                                  ? null
                                  : intent,
                            ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              AscentSwitchRow(
                title: 'Repeats every month',
                helper: 'Shows under Subscriptions & bills',
                value: _isRecurring,
                onChanged: _saving
                    ? null
                    : (val) => setState(() => _isRecurring = val),
              ),
              if (editing)
                AscentSwitchRow(
                  title: 'Remember name & category',
                  helper: 'Auto-fills future payments from the same sender',
                  value: _rememberRule,
                  onChanged: _saving
                      ? null
                      : (val) => setState(() => _rememberRule = val),
                ),
            ],
            const SizedBox(height: 18),
            AscentButton.primary(
              key: const ValueKey('money_add_save'),
              label: editing ? 'Save changes' : 'Save',
              expanded: true,
              loading: _saving,
              onPressed: _saving ? null : _saveTransaction,
            ),
          ],
        ),
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _pickDate() async {
    final picked = await showAscentDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (mounted && picked != null) {
      setState(
        () => _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        ),
      );
    }
  }

  Future<void> _pickAccount() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Paid with',
      actions: [
        for (final a in _accounts)
          AscentAction(a, a, switch (a) {
            'Cash' => AppIcons.payments,
            'Credit Card' => AppIcons.creditCard,
            _ => AppIcons.accountBalance,
          }),
      ],
    );
    if (mounted && pick != null) setState(() => _account = pick);
  }
}
