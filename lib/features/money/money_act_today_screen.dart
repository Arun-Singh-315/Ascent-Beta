import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/actions/open_apps.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_dispute.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'money_activity.dart';
import 'money_more_screens.dart';

/// Fraud recovery screen ("Act today"):
/// Reached from "Money left, but it wasn't me" or a disputed alert card.
/// Provides calm, India-specific numbered recovery steps (1-tap 1930 dialer
/// & cybercrime.gov.in), saves an optional complaint number right on the
/// transaction (0 DB migrations), and allows marking Refunded or reversing.
class MoneyActTodayScreen extends ConsumerStatefulWidget {
  const MoneyActTodayScreen({super.key, required this.txId});
  final int txId;

  @override
  ConsumerState<MoneyActTodayScreen> createState() =>
      _MoneyActTodayScreenState();
}

class _MoneyActTodayScreenState extends ConsumerState<MoneyActTodayScreen> {
  final _complaintCtrl = TextEditingController();
  bool _initialized = false;
  bool _busy = false;

  @override
  void dispose() {
    _complaintCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveComplaint(FinanceTransaction tx) async {
    setState(() => _busy = true);
    try {
      await TxVerificationActions(
        ref.read(databaseProvider),
      ).saveComplaintNumber(tx, _complaintCtrl.text);
      AscentHaptics.selectionClick();
      if (!mounted) return;
      AscentSnackBar.show(
        context,
        message: _complaintCtrl.text.trim().isEmpty
            ? 'Complaint number cleared'
            : 'Complaint number saved',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markRefunded(FinanceTransaction tx) async {
    setState(() => _busy = true);
    final actions = TxVerificationActions(ref.read(databaseProvider));
    final snapshot = tx;
    try {
      await actions.markRefunded(tx);
      AscentHaptics.mediumImpact();
      if (!mounted) return;
      AscentSnackBar.undo(
        context,
        message: 'Marked as refunded',
        onUndo: () => actions.restoreExact(snapshot),
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _itWasMe(FinanceTransaction tx) async {
    setState(() => _busy = true);
    final actions = TxVerificationActions(ref.read(databaseProvider));
    final snapshot = tx;
    try {
      await actions.confirm(tx);
      AscentHaptics.selectionClick();
      if (!mounted) return;
      AscentSnackBar.undo(
        context,
        message: 'Restored to your spending',
        onUndo: () => actions.restoreExact(snapshot),
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Uri uri, String fallbackMessage) async {
    final ok = await ref.read(openAppsProvider).view(uri);
    if (!ok && mounted) {
      AscentSnackBar.show(context, message: fallbackMessage);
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
        title: 'Act today',
        body: Center(
          child: Text(
            'This entry is no longer here.',
            style: AscentTextStyles.body.copyWith(color: t.labelSecondary),
          ),
        ),
      );
    }

    if (!_initialized) {
      _initialized = true;
      _complaintCtrl.text = complaintNumberOf(tx.notes) ?? '';
    }

    final amount = money(FinEngine.lineOf(tx).amountMinor, tx.currency);

    return MoneyScaffold(
      title: 'Act today',
      body: ListView(
        key: const ValueKey('money_act_today'),
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s12,
          AppSpace.s16,
          AppSpace.s24,
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? CalmBluePalette.darkDangerTint
                  : CalmBluePalette.dangerTint,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: t.danger.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.warningAmber, size: 18, color: t.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$amount marked as disputed',
                        style: AscentTextStyles.label.copyWith(
                          color: t.danger,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  "It's out of your spending, but the money isn't back yet. "
                  'Reporting quickly protects your refund.',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.label,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s16),
          AscentCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'FOUR QUICK STEPS',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                const _StepRow(
                  index: '1',
                  title: 'Call your bank',
                  subtitle: 'Use the number on the back of your card or app.',
                ),
                Divider(height: 18, color: t.separator),
                const _StepRow(
                  index: '2',
                  title: 'Block UPI or card',
                  subtitle:
                      'Freeze the card and change your UPI PIN right away.',
                ),
                Divider(height: 18, color: t.separator),
                _StepRow(
                  index: '3',
                  title: 'Call 1930',
                  subtitle: 'National cyber crime helpline (24×7, India).',
                  actionLabel: 'Call',
                  actionKey: const ValueKey('act_today_call_1930'),
                  onTap: () => _open(
                    Uri(scheme: 'tel', path: '1930'),
                    'Dial 1930 from your phone app.',
                  ),
                ),
                Divider(height: 18, color: t.separator),
                _StepRow(
                  index: '4',
                  title: 'File at cybercrime.gov.in',
                  subtitle: 'Keep the acknowledgement number below.',
                  actionLabel: 'Open',
                  actionKey: const ValueKey('act_today_cybercrime'),
                  onTap: () => _open(
                    Uri.parse('https://cybercrime.gov.in'),
                    'Open cybercrime.gov.in in your browser.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s16),
          AscentCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'COMPLAINT NUMBER (OPTIONAL)',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: 8),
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
                          key: const ValueKey('act_today_complaint_input'),
                          controller: _complaintCtrl,
                          enabled: !_busy,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _saveComplaint(tx),
                          style: AscentTextStyles.row.copyWith(color: t.label),
                          decoration: InputDecoration(
                            hintText: 'e.g. 2190451234',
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
                        key: const ValueKey('act_today_save_complaint'),
                        label: 'Save',
                        compact: true,
                        onPressed: _busy ? null : () => _saveComplaint(tx),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s20),
          AscentButton.primary(
            key: const ValueKey('act_today_mark_refunded'),
            label: 'Mark as refunded',
            icon: AppIcons.check,
            onPressed: _busy ? null : () => _markRefunded(tx),
          ),
          const SizedBox(height: 8),
          Center(
            child: AscentButton.ghost(
              key: const ValueKey('act_today_it_was_me'),
              label: 'It was me after all',
              onPressed: _busy ? null : () => _itWasMe(tx),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.actionKey,
    this.onTap,
  });

  final String index;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: t.separator),
            color: t.recessed,
          ),
          child: Text(
            index,
            style: AscentTextStyles.meta.copyWith(
              color: t.label,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AscentTextStyles.row.copyWith(
                  color: t.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onTap != null) ...[
          const SizedBox(width: 8),
          AscentButton.secondary(
            key: actionKey,
            label: actionLabel!,
            compact: true,
            onPressed: onTap,
          ),
        ],
      ],
    );
  }
}
