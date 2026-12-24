import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_dispute.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'money_act_today_screen.dart';
import 'money_activity.dart';
import 'money_category_picker.dart';
import 'money_more_screens.dart';

/// Focused verification screen ("Did you make this payment?"):
/// Opened from Money's amber alert card or any suspicious SMS transaction.
/// Three unambiguous outcomes — zero dead ends.
class MoneyVerifyScreen extends ConsumerStatefulWidget {
  const MoneyVerifyScreen({super.key, required this.txId});
  final int txId;

  @override
  ConsumerState<MoneyVerifyScreen> createState() => _MoneyVerifyScreenState();
}

class _MoneyVerifyScreenState extends ConsumerState<MoneyVerifyScreen> {
  String? _originalSms;
  bool _loadedSms = false;
  bool _busy = false;

  Future<void> _loadOriginalSms(int txId) async {
    if (_loadedSms) return;
    _loadedSms = true;
    try {
      final db = ref.read(databaseProvider);
      final ext = await (db.select(
        db.finExtractionTable,
      )..where((x) => x.transactionId.equals(txId))).getSingleOrNull();
      if (ext == null) return;
      final engine = await ref.read(finEngineProvider.future);
      final text = await engine.originalText(ext.id);
      if (mounted && text != null && text.trim().isNotEmpty) {
        setState(() => _originalSms = text.trim());
      }
    } catch (_) {
      // Original message text may be cleared for privacy.
    }
  }

  Future<void> _yesIPaid(FinanceTransaction tx) async {
    setState(() => _busy = true);
    try {
      await TxVerificationActions(ref.read(databaseProvider)).confirm(tx);
      AscentHaptics.selectionClick();
      if (!mounted) return;
      final picked = await showMoneyCategoryPicker(
        context,
        current: tx.category,
      );
      if (picked != null && picked.isNotEmpty) {
        final engine = await ref.read(finEngineProvider.future);
        await engine.setCategory(tx.id, picked);
      }
      if (!mounted) return;
      AscentSnackBar.show(
        context,
        message: picked != null
            ? 'Confirmed · sorted to $picked'
            : 'Confirmed payment',
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _wrongEntry(FinanceTransaction tx) async {
    setState(() => _busy = true);
    final actions = TxVerificationActions(ref.read(databaseProvider));
    final snapshot = tx;
    try {
      await actions.markWrongEntry(tx);
      AscentHaptics.mediumImpact();
      if (!mounted) return;
      AscentSnackBar.undo(
        context,
        message: 'Removed from your totals',
        onUndo: () => actions.restoreExact(snapshot),
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _notMe(FinanceTransaction tx) async {
    setState(() => _busy = true);
    try {
      await TxVerificationActions(ref.read(databaseProvider)).markDisputed(tx);
      AscentHaptics.mediumImpact();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => MoneyActTodayScreen(txId: tx.id),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tx = ref
        .watch(allTxnsProvider)
        .value
        ?.where((x) => x.id == widget.txId)
        .firstOrNull;

    if (tx == null) {
      return MoneyScaffold(
        title: 'Check payment',
        body: Center(
          child: Text(
            'This payment is no longer here.',
            style: AscentTextStyles.body.copyWith(color: t.labelSecondary),
          ),
        ),
      );
    }

    _loadOriginalSms(tx.id);
    final amount = money(FinEngine.lineOf(tx).amountMinor, tx.currency);
    final source = switch (tx.origin) {
      'auto' => 'Detected automatically',
      'manual' => 'Added manually',
      final s => s,
    };

    return MoneyScaffold(
      title: 'Did you make this payment?',
      body: ListView(
        key: const ValueKey('money_verify_screen'),
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s12,
          AppSpace.s16,
          AppSpace.s24,
        ),
        children: [
          AscentCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  amount,
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.heroNumber,
                  ).copyWith(color: t.label),
                ),
                const SizedBox(height: 4),
                Text(
                  tx.title,
                  style: AscentTextStyles.section.copyWith(color: t.label),
                ),
                const SizedBox(height: 6),
                Text(
                  '${DateFormat('EEE d MMM y, h:mm a').format(tx.date)} · $source',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                if (tx.refId != null && tx.refId!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Ref: ${tx.refId}',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Divider(height: 1, color: t.separator),
                const SizedBox(height: 12),
                Text(
                  'ORIGINAL MESSAGE',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelTertiary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _originalSms ??
                      'Original message text is not stored on this entry.',
                  style: AscentTextStyles.meta.copyWith(
                    color: _originalSms != null ? t.label : t.labelSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Check your bank statement first — if nothing left your account, '
              'the message was misread.',
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s20),
          AscentButton.primary(
            key: const ValueKey('verify_yes_paid'),
            label: 'Yes, I paid this',
            icon: AppIcons.check,
            onPressed: _busy ? null : () => _yesIPaid(tx),
          ),
          const SizedBox(height: 10),
          AscentButton.secondary(
            key: const ValueKey('verify_wrong_entry'),
            label: 'Wrong entry, no money left',
            onPressed: _busy ? null : () => _wrongEntry(tx),
          ),
          const SizedBox(height: 10),
          AscentButton.destructive(
            key: const ValueKey('verify_not_me'),
            label: "Money left, but it wasn't me",
            icon: AppIcons.warningAmber,
            onPressed: _busy ? null : () => _notMe(tx),
          ),
        ],
      ),
    );
  }
}
