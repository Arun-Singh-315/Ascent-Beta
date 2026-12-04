import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_notification_sync.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/finance/fin_sms_sync.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import 'money_format.dart';

Future<void> openMoneySources(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const MoneySourcesScreen()));

/// Where Money's automatic entries come from, what each source reads, and
/// what is waiting to be checked.
class MoneySourcesScreen extends ConsumerWidget {
  const MoneySourcesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviews = ref.watch(finReviewItemsProvider).value ?? const [];
    return AscentScaffold(
      title: 'Automatic money',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          const _SmsCard(),
          const SizedBox(height: 16),
          const _AlertsCard(),
          const SizedBox(height: 28),
          _ReviewSection(items: reviews),
        ],
      ),
    );
  }
}

class _SmsCard extends ConsumerStatefulWidget {
  const _SmsCard();

  @override
  ConsumerState<_SmsCard> createState() => _SmsCardState();
}

class _SmsCardState extends ConsumerState<_SmsCard> {
  int _days = 90;
  bool _busy = false;

  Future<void> _run(Future<void> Function(FinSmsSync s) job) async {
    setState(() => _busy = true);
    try {
      await job(await ref.read(finSmsSyncProvider.future));
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not read SMS. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _report(FinSyncReport r) => _reportSync(context, r);

  Future<void> _turnOn() => _run((s) async {
    final r = await s.turnOn(days: _days);
    if (!mounted) return;
    if (r == null) {
      AscentSnackBar.show(
        context,
        message: 'SMS stays off. You can still add money by hand.',
      );
      return;
    }
    _report(r);
  });

  Future<void> _turnOff() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Turn off bank SMS',
      actions: const [
        AscentAction('off', 'Turn off', AppIcons.pause),
        AscentAction(
          'forget',
          'Turn off and delete read messages',
          AppIcons.delete,
        ),
      ],
    );
    if (pick == null) return;
    await _run((s) => s.turnOff(forget: pick == 'forget'));
    if (mounted) {
      AscentSnackBar.show(
        context,
        message: pick == 'forget'
            ? 'Turned off. Read messages deleted; your payments stay.'
            : 'Turned off. Your payments stay.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final state = ref.watch(finSmsStateProvider).value;
    final on = state?.enabled ?? false;
    return _SourceFrame(
      key: const ValueKey('money_sms_card'),
      icon: AppIcons.inbox,
      title: 'Bank SMS',
      statusKey: 'money_sms_status',
      status: _sourceStatus(state),
      problem: on && state?.lastError != null,
      lines: const [
        'Reads only messages from banks and payment apps. Personal messages are skipped on the phone and never read.',
        'Each payment is counted once, even if your bank also emails you.',
        'Everything stays on this phone. Message text is encrypted and cleared after 90 days.',
      ],
      children: [
        if (!on) ...[
          Text(
            'Read payments from the last',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
          const SizedBox(height: 6),
          AscentSegmentedControl<int>(
            key: const ValueKey('money_sms_range'),
            segments: const [
              AscentSegment(value: 30, label: 'Month'),
              AscentSegment(value: 90, label: '3 months'),
              AscentSegment(value: 180, label: '6 months'),
            ],
            selected: _days,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _days = v);
            },
          ),
          const SizedBox(height: 14),
          AscentButton.primary(
            key: const ValueKey('money_sms_turn_on'),
            label: 'Turn on',
            expanded: true,
            loading: _busy,
            onPressed: _busy ? null : _turnOn,
          ),
        ] else
          Row(
            children: [
              Expanded(
                child: AscentButton.tonal(
                  key: const ValueKey('money_sms_check'),
                  label: 'Check now',
                  icon: AppIcons.refresh,
                  loading: _busy,
                  onPressed: _busy
                      ? null
                      : () => _run((s) async => _report(await s.sync())),
                ),
              ),
              const SizedBox(width: 10),
              AscentButton.ghost(
                key: const ValueKey('money_sms_turn_off'),
                label: 'Turn off',
                onPressed: _busy ? null : _turnOff,
              ),
            ],
          ),
      ],
    );
  }
}

void _reportSync(BuildContext context, FinSyncReport r) {
  if (!context.mounted) return;
  if (r.error != null) {
    AscentSnackBar.error(context, message: r.error!);
    return;
  }
  final found = r.created + r.linked;
  AscentSnackBar.show(
    context,
    message: found == 0 && r.review == 0
        ? 'Nothing new'
        : [
            if (r.created > 0)
              '${r.created} new ${r.created == 1 ? 'payment' : 'payments'}',
            if (r.review > 0) '${r.review} to check',
          ].join(' · '),
  );
}

String _sourceStatus(FinSourceState? s) {
  if (s == null || !s.enabled) return 'Off';
  if (s.lastError != null) return s.lastError!;
  final at = s.lastSyncAt;
  if (at == null) return 'On';
  final ago = DateTime.now().difference(at);
  final when = ago.inMinutes < 1
      ? 'just now'
      : ago.inHours < 1
      ? '${ago.inMinutes} min ago'
      : ago.inDays < 1
      ? '${ago.inHours} h ago'
      : DateFormat('d MMM').format(at);
  return 'On · checked $when';
}

/// One source's card: tile, name and status, what it reads (three short
/// promises), then its controls.
class _SourceFrame extends StatelessWidget {
  const _SourceFrame({
    super.key,
    required this.icon,
    required this.title,
    required this.status,
    required this.statusKey,
    required this.lines,
    required this.children,
    this.problem = false,
  });
  final IconData icon;
  final String title, status, statusKey;
  final List<String> lines;
  final List<Widget> children;
  final bool problem;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: t.money.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: t.money),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AscentTextStyles.section.copyWith(color: t.label),
                    ),
                    Text(
                      status,
                      key: ValueKey(statusKey),
                      style: AscentTextStyles.meta.copyWith(
                        color: problem ? t.danger : t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 8),
                    child: Icon(
                      AppIcons.checkCircle,
                      size: 16,
                      color: t.success,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

/// Payment-app alerts: Google Pay, PhonePe, Paytm and bank apps.
class _AlertsCard extends ConsumerStatefulWidget {
  const _AlertsCard();

  @override
  ConsumerState<_AlertsCard> createState() => _AlertsCardState();
}

class _AlertsCardState extends ConsumerState<_AlertsCard>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool? _access;
  List<PaymentApp> _apps = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android's settings: see whether access was given.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check(syncIfOn: true);
  }

  Future<void> _check({bool syncIfOn = false}) async {
    final g = ref.read(alertGatewayProvider);
    final access = await g.access();
    List<PaymentApp> apps;
    try {
      apps = await g.installed();
    } catch (_) {
      apps = const [];
    }
    if (!mounted) return;
    setState(() {
      _access = access;
      _apps = apps;
    });
    final on = ref.read(finAlertStateProvider).value?.enabled ?? false;
    if (syncIfOn && on && access) {
      try {
        await (await ref.read(finAlertSyncProvider.future)).sync();
      } catch (_) {}
    }
  }

  Future<void> _run(Future<void> Function(FinNotificationSync s) job) async {
    setState(() => _busy = true);
    try {
      await job(await ref.read(finAlertSyncProvider.future));
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not read alerts. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _turnOn() => _run((s) async {
    final r = await s.turnOn();
    if (!mounted) return;
    if (r == AlertsTurnOn.needsAccess) {
      AscentSnackBar.show(
        context,
        message: 'Find Ascent in the list and allow it, then come back.',
      );
    }
    await _check();
  });

  Future<void> _turnOff() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Turn off payment app alerts',
      actions: const [
        AscentAction('off', 'Turn off', AppIcons.pause),
        AscentAction(
          'forget',
          'Turn off and delete read alerts',
          AppIcons.delete,
        ),
      ],
    );
    if (pick == null) return;
    await _run((s) => s.turnOff(forget: pick == 'forget'));
    if (mounted) {
      AscentSnackBar.show(
        context,
        message: pick == 'forget'
            ? 'Turned off. Read alerts deleted; your payments stay.'
            : 'Turned off. Your payments stay.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final state = ref.watch(finAlertStateProvider).value;
    final on = state?.enabled ?? false;
    final waiting = on && _access == false;
    return _SourceFrame(
      key: const ValueKey('money_alerts_card'),
      icon: AppIcons.notificationsActive,
      title: 'Payment app alerts',
      statusKey: 'money_alerts_status',
      status: waiting ? 'Needs notification access' : _sourceStatus(state),
      problem: waiting || (on && state?.lastError != null),
      lines: const [
        'Catches payments the moment Google Pay, PhonePe, Paytm or your bank app tells you, even while Ascent is closed.',
        'Looks only at those apps. Every other notification is ignored and never stored.',
        'A payment that also comes by SMS is still counted once.',
      ],
      children: [
        if (_apps.isNotEmpty) ...[
          Text(
            'On this phone',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
          const SizedBox(height: 6),
          Wrap(
            key: const ValueKey('money_alerts_apps'),
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in _apps)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: t.recessed,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    a.name,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (!on)
          AscentButton.primary(
            key: const ValueKey('money_alerts_turn_on'),
            label: 'Turn on',
            expanded: true,
            loading: _busy,
            onPressed: _busy ? null : _turnOn,
          )
        else if (waiting)
          Row(
            children: [
              Expanded(
                child: AscentButton.primary(
                  key: const ValueKey('money_alerts_allow'),
                  label: 'Allow access',
                  onPressed: () =>
                      ref.read(alertGatewayProvider).openSettings(),
                ),
              ),
              const SizedBox(width: 10),
              AscentButton.ghost(
                key: const ValueKey('money_alerts_turn_off'),
                label: 'Turn off',
                onPressed: _busy ? null : _turnOff,
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: AscentButton.tonal(
                  key: const ValueKey('money_alerts_check'),
                  label: 'Check now',
                  icon: AppIcons.refresh,
                  loading: _busy,
                  onPressed: _busy
                      ? null
                      : () => _run((s) async {
                          final r = await s.sync();
                          if (context.mounted) _reportSync(context, r);
                        }),
                ),
              ),
              const SizedBox(width: 10),
              AscentButton.ghost(
                key: const ValueKey('money_alerts_turn_off'),
                label: 'Turn off',
                onPressed: _busy ? null : _turnOff,
              ),
            ],
          ),
      ],
    );
  }
}

class _ReviewSection extends ConsumerWidget {
  const _ReviewSection({required this.items});
  final List<FinReviewItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          items.isEmpty ? 'To check' : 'To check · ${items.length}',
          style: AscentTextStyles.section.copyWith(color: t.label),
        ),
        const SizedBox(height: 4),
        Text(
          'Payments Ascent wasn’t sure about. Nothing here counts until you add it.',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const EmptyState.inline(
            key: ValueKey('money_review_empty'),
            icon: AppIcons.checkCircle,
            title: 'Nothing to check',
          )
        else
          for (final i in items) _ReviewRow(item: i),
      ],
    );
  }
}

class _ReviewRow extends ConsumerWidget {
  const _ReviewRow({required this.item});
  final FinReviewItem item;

  Future<void> _do(BuildContext context, WidgetRef ref, String what) async {
    HapticFeedback.lightImpact();
    try {
      final e = await ref.read(finEngineProvider.future);
      switch (what) {
        case 'add':
          await e.confirmReview(item.review.id);
        case 'same':
          await e.mergeReview(item.review.id);
        case 'ignore':
          await e.ignoreReview(item.review.id);
      }
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not save. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final f = item.found;
    final credit = f.direction == 'credit';
    final title = f.merchantRaw == null
        ? (credit ? 'Money received' : 'Payment')
        : merchantName(f.merchantRaw!);
    final amount =
        '${credit ? '+' : ''}${f.currency == 'INR' ? inr(f.amountMinor / 100) : '${f.currency} ${(f.amountMinor / 100).toStringAsFixed(2)}'}';
    final c = item.candidate;
    final id = item.review.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AscentCard.solid(
        key: ValueKey('money_review_$id'),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                ),
                Text(
                  amount,
                  style: AscentTextStyles.value.copyWith(
                    color: credit ? t.success : t.label,
                    fontSize: 17,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              [
                DateFormat('d MMM, h:mm a').format(f.occurredAt),
                if (f.bank != null) f.bank!,
                if (f.accountLast4 != null) '••${f.accountLast4}',
                'from ${f.source == 'sms' ? 'SMS' : f.source}',
              ].join(' · '),
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
            const SizedBox(height: 6),
            Text(
              c != null
                  ? '${item.review.note}: “${c.title}”, ${inr(c.amount)} on ${DateFormat('d MMM').format(c.date)}'
                  : item.review.note,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (c != null)
                  AscentButton.tonal(
                    key: ValueKey('money_review_${id}_same'),
                    label: 'Same payment',
                    compact: true,
                    onPressed: () => _do(context, ref, 'same'),
                  ),
                AscentButton.tonal(
                  key: ValueKey('money_review_${id}_add'),
                  label: c != null ? 'Add as new' : 'Add',
                  compact: true,
                  onPressed: () => _do(context, ref, 'add'),
                ),
                AscentButton.ghost(
                  key: ValueKey('money_review_${id}_ignore'),
                  label: 'Ignore',
                  compact: true,
                  onPressed: () => _do(context, ref, 'ignore'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
