import 'package:ascent/shared/icons/app_icons.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/finance/fin_providers.dart';
import '../core/finance/fin_gmail_sync.dart';
import '../core/finance/fin_notification_sync.dart';
import '../core/finance/fin_sms_sync.dart';
import '../core/providers/local_day_provider.dart';
import '../core/providers/settings_provider.dart';

/// One app-wide clock and privacy boundary, independent of the current tab.
class WorkspaceLifecycle extends ConsumerStatefulWidget {
  const WorkspaceLifecycle({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<WorkspaceLifecycle> createState() => _WorkspaceLifecycleState();
}

class _WorkspaceLifecycleState extends ConsumerState<WorkspaceLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _obscured = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMoney());
  }

  DateTime? _lastMoneySync;

  /// Reads new payment-app alerts, bank SMS and bank emails into Money
  /// when the user turned them on. Quiet: it never shows an error here
  /// (the Automatic money screen does).
  Future<void> _syncMoney() async {
    if (!mounted) return;
    final prefs = ref.read(sharedPreferencesProvider);
    final sms = FinSmsSync.isOn(prefs),
        alerts = FinNotificationSync.isOn(prefs),
        gmail = FinGmailSync.isOn(prefs);
    if (!sms && !alerts && !gmail) return;
    final now = DateTime.now();
    if (_lastMoneySync != null &&
        now.difference(_lastMoneySync!) < const Duration(minutes: 2)) {
      return;
    }
    _lastMoneySync = now;
    // App alerts first: when the bank SMS for the same payment follows,
    // it joins the payment instead of adding another.
    try {
      if (alerts) await (await ref.read(finAlertSyncProvider.future)).sync();
    } catch (_) {}
    try {
      if (sms) await (await ref.read(finSmsSyncProvider.future)).sync();
    } catch (_) {}
    // Gmail last: it is online and slowest, and its alerts usually repeat
    // what SMS already gave.
    try {
      if (gmail) await (await ref.read(finGmailSyncProvider.future)).sync();
    } catch (_) {}
  }

  void _schedule() {
    _timer?.cancel();
    final now = DateTime.now();
    final next = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    _timer = Timer(next.difference(now), () {
      if (!mounted) return;
      ref.read(localClockProvider.notifier).refresh();
      _schedule();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(localClockProvider.notifier).refresh();
      _schedule();
      _syncMoney();
    }

    setState(() => _obscured = state != AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(offstage: _obscured, child: widget.child),
      if (_obscured)
        ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: const Center(child: Icon(AppIcons.lockOutline)),
        ),
    ],
  );
}
