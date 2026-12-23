import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/contacts/phone_contacts.dart';
import '../../core/finance/fin_notification_sync.dart';
import '../../core/finance/fin_sms_sync.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/notifications/reminder_alarm_bridge.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';
import '../money/money_sources_screen.dart';

/// What Ascent may use on this phone — every permission under one roof.
enum PhoneAccess {
  notifications,
  alarms,
  battery,
  contacts,
  location,
  sms,
  paymentAlerts,
}

/// Reads and asks for phone access. Swapped out in tests.
class PhoneAccessGateway {
  const PhoneAccessGateway();

  Future<bool> granted(PhoneAccess a) async {
    try {
      return switch (a) {
        PhoneAccess.notifications =>
          await NotificationService.instance.areNotificationsEnabled(),
        PhoneAccess.alarms =>
          (await ReminderAlarmBridge.access())['exact'] == true,
        PhoneAccess.battery =>
          (await ReminderAlarmBridge.access())['ignoringBattery'] == true,
        PhoneAccess.location => switch (await Geolocator.checkPermission()) {
          LocationPermission.always || LocationPermission.whileInUse => true,
          _ => false,
        },
        PhoneAccess.contacts => await const PhoneContacts().granted(),
        PhoneAccess.sms => await DeviceSmsGateway().granted(),
        PhoneAccess.paymentAlerts => await DeviceAlertGateway().access(),
      };
    } catch (_) {
      return false;
    }
  }

  /// Shows Android's own prompt where there is one; otherwise opens the
  /// right page of the phone's Settings.
  Future<void> ask(PhoneAccess a) async {
    try {
      switch (a) {
        case PhoneAccess.notifications:
          final ok = await NotificationService.instance.requestPermissions();
          if (!ok) await Geolocator.openAppSettings();
        case PhoneAccess.alarms:
          await ReminderAlarmBridge.requestAccess();
        case PhoneAccess.battery:
          await Geolocator.openAppSettings();
        case PhoneAccess.location:
          final p = await Geolocator.requestPermission();
          if (p == LocationPermission.deniedForever) {
            await Geolocator.openAppSettings();
          }
        case PhoneAccess.contacts:
          final ok = await const PhoneContacts().request();
          if (!ok) await Geolocator.openAppSettings();
        case PhoneAccess.sms:
          final ok = await DeviceSmsGateway().request();
          if (!ok) await Geolocator.openAppSettings();
        case PhoneAccess.paymentAlerts:
          await DeviceAlertGateway().openSettings();
      }
    } catch (_) {
      await Geolocator.openAppSettings();
    }
  }

  Future<void> openAppInfo() => Geolocator.openAppSettings();
}

final phoneAccessGatewayProvider = Provider<PhoneAccessGateway>(
  (_) => const PhoneAccessGateway(),
);

typedef _Info = ({IconData icon, Color tint, String title, String why});

_Info _info(PhoneAccess a) => switch (a) {
  PhoneAccess.notifications => (
    icon: AppIcons.notificationsActive,
    tint: PillarTints.plan,
    title: 'Notifications',
    why: 'Reminders, medicine doses and timers',
  ),
  PhoneAccess.alarms => (
    icon: AppIcons.alarmOn,
    tint: PillarTints.grow,
    title: 'Alarms on time',
    why: 'Reminders ring at the exact minute',
  ),
  PhoneAccess.battery => (
    icon: AppIcons.openInNew,
    tint: PillarTints.grow,
    title: 'Battery (Unrestricted)',
    why: 'Prevents the phone from delaying reminders when locked',
  ),
  PhoneAccess.contacts => (
    icon: AppIcons.phoneCall,
    tint: PillarTints.think,
    title: 'Contacts',
    why: '“Call mom” to-dos call the right number',
  ),
  PhoneAccess.location => (
    icon: AppIcons.locationOn,
    tint: PillarTints.think,
    title: 'Location',
    why: 'Travel’s “I’m here” and the weather',
  ),
  PhoneAccess.sms => (
    icon: AppIcons.inbox,
    tint: PillarTints.money,
    title: 'SMS',
    why: 'Spends from bank messages, trips from ticket messages',
  ),
  PhoneAccess.paymentAlerts => (
    icon: AppIcons.chatBubbleOutline,
    tint: PillarTints.money,
    title: 'Payment app alerts',
    why: 'Logs GPay, PhonePe and Paytm payments',
  ),
};

/// Every permission Ascent can use, with what it's for and one tap to turn
/// it on. Ascent still asks at the moment a feature needs it; this page is
/// where you see and change all of it.
class PhoneAccessScreen extends ConsumerStatefulWidget {
  const PhoneAccessScreen({super.key});

  @override
  ConsumerState<PhoneAccessScreen> createState() => _PhoneAccessScreenState();
}

class _PhoneAccessScreenState extends ConsumerState<PhoneAccessScreen>
    with WidgetsBindingObserver {
  Map<PhoneAccess, bool>? _on;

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

  // Coming back from the phone's Settings: read everything again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final gate = ref.read(phoneAccessGatewayProvider);
    final on = {for (final a in PhoneAccess.values) a: await gate.granted(a)};
    if (mounted) setState(() => _on = on);
  }

  Future<void> _turnOn(PhoneAccess a) async {
    AscentHaptics.lightImpact();
    // Money sources pick how far back to read, so they turn on there.
    if (a == PhoneAccess.sms || a == PhoneAccess.paymentAlerts) {
      await openMoneySources(context);
    } else {
      await ref.read(phoneAccessGatewayProvider).ask(a);
    }
    await _check();
    if (mounted && _on?[a] == true) {
      AscentSnackBar.success(context, message: '${_info(a).title} is on');
    }
  }

  Future<void> _allowMissing() async {
    final on = _on;
    if (on == null) return;
    final missing = PhoneAccess.values
        .where((a) => on[a] != true)
        .where((a) => a != PhoneAccess.sms && a != PhoneAccess.paymentAlerts)
        .toList();
    if (missing.isEmpty) {
      await openMoneySources(context);
      await _check();
      return;
    }
    for (final a in missing) {
      if (!mounted) return;
      await ref.read(phoneAccessGatewayProvider).ask(a);
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final on = _on;
    final count = on?.values.where((v) => v).length ?? 0;
    final hasMissing = on != null && count < PhoneAccess.values.length;
    return AscentScaffold(
      title: 'Permissions',
      showFeatureHelp: false,
      backgroundColor: context.glass.bg,
      body: ListView(
        key: const ValueKey('phone_access_list'),
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          AppSpace.s24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  on == null
                      ? 'Checking…'
                      : '$count of ${PhoneAccess.values.length} allowed',
                  key: const ValueKey('phone_access_count'),
                  style: AscentTextStyles.label.copyWith(
                    color: t.label,
                    fontSize: 17,
                  ),
                ),
              ),
              if (hasMissing)
                AscentButton.primary(
                  key: const ValueKey('phone_access_allow_all'),
                  label: 'Allow missing',
                  compact: true,
                  onPressed: _allowMissing,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            'Every phone permission lives here under one roof. Manage or '
            'turn them on without jumping between screens.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s16),
          GroupedList(
            rows: [
              for (final a in PhoneAccess.values)
                GroupedRow(
                  key: ValueKey('phone_access_${a.name}'),
                  title: _info(a).title,
                  subtitle: _info(a).why,
                  leading: GroupedRow.tile(
                    context,
                    _info(a).icon,
                    // Plan blue is too dark on the night surface; the
                    // action role reads in both themes.
                    color: a == PhoneAccess.notifications
                        ? t.action
                        : _info(a).tint,
                  ),
                  trailing: on == null
                      ? null
                      : on[a] == true
                      ? _OnBadge(key: ValueKey('phone_access_on_${a.name}'))
                      : AscentSmallButton.filled(
                          key: ValueKey('phone_access_turn_on_${a.name}'),
                          label: 'Turn on',
                          onPressed: () => _turnOn(a),
                        ),
                  onTap: on?[a] == true
                      ? () => ref.read(phoneAccessGatewayProvider).openAppInfo()
                      : () => _turnOn(a),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s24),
          GroupedList(
            rows: [
              GroupedRow(
                key: const ValueKey('phone_access_app_info'),
                title: 'Battery and all permissions',
                subtitle:
                    'Set battery to Unrestricted so reminders ring '
                    'when the phone is locked',
                leading: GroupedRow.tile(context, AppIcons.openInNew),
                trailing: Icon(AppIcons.chevronRight, color: t.labelTertiary),
                onTap: () => ref.read(phoneAccessGatewayProvider).openAppInfo(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OnBadge extends StatelessWidget {
  const _OnBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(AppIcons.checkCircle, size: 16, color: t.success),
        const SizedBox(width: 4),
        Text('On', style: AscentTextStyles.label.copyWith(color: t.success)),
      ],
    );
  }
}
