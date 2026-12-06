import 'dart:async';
import '../../shared/widgets/app_text_field.dart';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/ascent_switch.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../core/security/app_lock_provider.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:drift/drift.dart' as drift;
import 'package:intl/intl.dart';

import '../../app/theme/dimension_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/notifications/reminder_alarm_bridge.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../features/home/widgets/day_one_tutorial_card.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/row_chevron.dart';
import '../you/you_screen.dart' show showMeAround;
import 'package:geolocator/geolocator.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';
import 'package:ascent/shared/widgets/ascent_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  final _nameController = TextEditingController();
  final _roleController = TextEditingController();
  DateTime? _dateOfBirth;
  bool _profileLoaded = false;

  // Collapsible section visibility states to keep UI calm & decluttered

  // Live Permission & System Access States
  bool _notificationsAllowed = false;
  bool _alarmsAllowed = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveDebounce?.cancel();
    _nameController.dispose();
    _roleController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final profile = ref.read(userProfileStreamProvider).value;
    if (profile != null) {
      _initFromProfile(profile);
    }
    _checkAllPermissions();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAllPermissions();
    }
  }

  Future<void> _checkAllPermissions() async {
    if (!mounted) return;
    try {
      bool notif = false;
      try {
        notif = await NotificationService.instance.areNotificationsEnabled();
      } catch (_) {}

      bool alarmReady = notif;
      try {
        final access = await ReminderAlarmBridge.access();
        alarmReady = access['exact'] == true;
      } catch (_) {}

      if (mounted) {
        setState(() {
          _notificationsAllowed = notif;
          _alarmsAllowed = alarmReady;
        });
      }
    } catch (_) {}
  }

  Future<void> _openSystemAppSettings() async {
    HapticFeedback.lightImpact();
    try {
      final opened = await Geolocator.openAppSettings();
      if (!opened && mounted) {
        AscentSnackBar.show(
          context,
          message: 'Open phone Settings > Apps > Ascent to manage permissions.',
        );
      }
    } catch (_) {
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: 'Open phone Settings > Apps > Ascent to manage permissions.',
        );
      }
    }
  }

  Future<void> _requestNotificationAccess() async {
    HapticFeedback.lightImpact();
    try {
      await NotificationService.instance.requestPermissions();
      await NotificationService.instance.requestExactAlarmsPermission();
    } catch (_) {}
    await _checkAllPermissions();
  }

  Future<void> _requestAlarmAccess() async {
    HapticFeedback.lightImpact();
    try {
      await ReminderAlarmBridge.requestAccess();
    } catch (_) {
      await _openSystemAppSettings();
    }
    await _checkAllPermissions();
  }

  void _initFromProfile(UserProfile? profile) {
    if (profile == null || _profileLoaded) return;
    _profileLoaded = true;
    _nameController.text = profile.name;
    _roleController.text = profile.targetRole;
    _dateOfBirth = profile.dateOfBirth;
  }

  bool _isSaving = false;
  Timer? _saveDebounce;

  /// Settings apply as you go (iOS style): typing saves after a short pause,
  /// pickers save at once, and leaving the screen flushes anything pending.
  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), _saveProfile);
  }

  Future<void> _saveProfile() async {
    _saveDebounce?.cancel();
    if (_isSaving) return;
    _isSaving = true;
    try {
      final profileDao = ref.read(userProfileDaoProvider);
      final current = await profileDao.getProfile();
      await profileDao.upsertProfile(
        UserProfileTableCompanion(
          id: drift.Value(current?.id ?? 1),
          name: drift.Value(_nameController.text.trim()),
          targetRole: drift.Value(_roleController.text.trim()),
          targetCompanies: drift.Value(current?.targetCompanies ?? '[]'),
          interviewDate: drift.Value(current?.interviewDate),
          dateOfBirth: drift.Value(_dateOfBirth),
          weeklyHoursAvailable: drift.Value(
            current?.weeklyHoursAvailable ?? 10,
          ),
          preferredStudyWindow: drift.Value(
            current?.preferredStudyWindow ?? 'morning',
          ),
          onboardingComplete: const drift.Value(true),
          updatedAt: drift.Value(DateTime.now()),
        ),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: 'Couldn\'t save your profile. Please try again.',
        );
      }
    } finally {
      _isSaving = false;
    }
  }

  Future<void> _persistAndReturn() async {
    await _saveProfile();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  void _confirmResetData() {
    showAscentSheet(
      context: context,
      framed: false,
      builder: (ctx) {
        final g = ctx.glass;
        return Container(
          padding: const EdgeInsets.all(AppSpace.s24),
          decoration: BoxDecoration(
            color: g.bg,
            borderRadius: const BorderRadius.vertical(
              top: AppGeometry.radiusr24,
            ),
            border: Border(
              top: BorderSide(
                color: g.coral.withValues(alpha: 0.3),
                width: AppBorderScale.w1point5,
              ),
            ),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTag(
                  width: 50,
                  height: 50,
                  nightDecoration: BoxDecoration(
                    color: g.coralSoft,
                    shape: BoxShape.circle,
                    border: Border.all(color: g.coral.withValues(alpha: 0.3)),
                  ),
                  child: Icon(AppIcons.warningAmber, color: g.coral, size: 28),
                ),
                const SizedBox(height: 16),
                Text(
                  'Reset All Data?',
                  style: AscentTextStyles.displaySmall.copyWith(color: g.ink),
                ),
                const SizedBox(height: 8),
                Text(
                  'This will wipe all tasks, applications, consistency history, and reset your onboarding flow. This action cannot be undone.',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.bodyMedium.copyWith(
                    color: g.inkMuted,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: AscentButton.outlined(
                        label: 'Cancel',
                        compact: true,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AscentButton.destructive(
                        label: 'Reset everything',
                        onPressed: () async {
                          final nav = Navigator.of(ctx);
                          nav.pop();
                          final prefs = ref.read(sharedPreferencesProvider);
                          await prefs.clear();
                          final db = ref.read(databaseProvider);
                          await db.wipeAllUserData();
                          try {
                            await NotificationService.instance.cancelAll();
                          } catch (_) {}

                          if (mounted) {
                            context.go('/onboarding');
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// A tappable settings row that opens something.
  Widget _linkRow({
    Key? key,
    required IconData icon,
    required Color tint,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) => GroupedRow(
    key: key,
    leading: GroupedRow.tile(context, icon, color: tint),
    title: title,
    subtitle: subtitle,
    trailing: const RowChevron(),
    onTap: () {
      HapticFeedback.selectionClick();
      onTap();
    },
  );

  Widget _buildNotificationsSection() {
    final g = context.glass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: 'Notifications'),
        AscentCard(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildPermissionTile(
                icon: AppIcons.notificationsActive,
                iconColor: g.clay,
                iconBg: g.claySoft,
                title: 'Notifications',
                subtitle: 'Reminders, focus timers and your daily briefing',
                isGranted: _notificationsAllowed,
                grantedLabel: 'Allowed',
                actionLabel: 'Allow',
                onAction: _requestNotificationAccess,
              ),
              _Divider(color: g.line),
              AscentSwitchRow(
                title: 'Check-ins',
                helper:
                    'A morning plan at 8:30, short bundles at 11:30 and 18:30, and your buddy asking how things went when you said you’d do them.',
                value: ref.watch(thingsCheckInsEnabledProvider),
                onChanged: ref
                    .read(thingsCheckInsEnabledProvider.notifier)
                    .setEnabled,
              ),
              _Divider(color: g.line),
              _buildPermissionTile(
                icon: AppIcons.alarmOn,
                iconColor: g.amber,
                iconBg: g.amberSoft,
                title: 'Alarms that ring',
                subtitle:
                    'Exact times and full-screen alarms on the lock screen',
                isGranted: _alarmsAllowed,
                grantedLabel: 'Ready',
                actionLabel: 'Set up',
                onAction: _requestAlarmAccess,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s12),
        GroupedList(
          rows: [
            _linkRow(
              key: const ValueKey('settings_battery'),
              icon: AppIcons.openInNew,
              tint: g.amber,
              title: 'Battery and app info',
              subtitle: 'Set battery to Unrestricted so alarms ring on time',
              onTap: _openSystemAppSettings,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPermissionTile({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    required String subtitle,
    required bool isGranted,
    required String grantedLabel,
    String neededLabel = 'Needed',
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    final g = context.glass;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTag(
            padding: const EdgeInsets.all(AppSpace.s8),
            nightDecoration: BoxDecoration(
              color: iconBg,
              borderRadius: AppGeometry.roundedr10,
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: AppSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpace.s8,
                  runSpacing: AppSpace.s4,
                  children: [
                    Text(
                      title,
                      style: AscentTextStyles.labelMedium
                          .copyWith(color: g.ink)
                          .merge(AppTypeRoles.typeRole8),
                    ),
                    AppTag(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.s8,
                        vertical: AppSpace.s2,
                      ),
                      nightDecoration: BoxDecoration(
                        color: isGranted ? g.sageSoft : g.coralSoft,
                        borderRadius: AppGeometry.roundedr8,
                        border: Border.all(
                          color: isGranted
                              ? g.sage.withValues(alpha: 0.3)
                              : g.coral.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isGranted
                                ? AppIcons.checkCircle
                                : AppIcons.infoOutline,
                            size: 12,
                            color: isGranted ? g.sage : g.coral,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isGranted ? grantedLabel : neededLabel,
                            style: AscentTextStyles.labelSmall.copyWith(
                              color: isGranted ? g.sage : g.coral,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AscentTextStyles.bodySmall.copyWith(
                    color: g.inkMuted,
                    height: 1.3,
                  ),
                ),
                if (!isGranted) ...[
                  const SizedBox(height: AppSpace.s6),
                  AscentButton.outlined(
                    label: actionLabel,
                    compact: true,
                    onPressed: onAction,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showSetPinDialog(
    BuildContext context, {
    bool isChanging = false,
  }) async {
    final pinController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorText;

    return showAscentFrostedDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final g = ctx.glass;
          return AscentDialog(
            icon: AppIcons.lockOutline,
            title: isChanging ? 'Change PIN' : 'Set Master PIN',
            contentWidget: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Set a 4-digit PIN to secure your Ascent workspace and prevent unauthorized access.',
                  style: AscentTextStyles.bodySmall.copyWith(color: g.inkMuted),
                ),
                const SizedBox(height: 16),
                FieldLabel(
                  label: 'New 4-digit PIN',
                  child: TextField(
                    key: const ValueKey('set_pin_input'),
                    controller: pinController,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 4,
                    style: TextStyle(
                      letterSpacing: 4,
                      color: g.ink,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(counterText: ''),
                  ),
                ),
                const SizedBox(height: 12),
                FieldLabel(
                  label: 'Confirm PIN',
                  child: TextField(
                    key: const ValueKey('confirm_pin_input'),
                    controller: confirmController,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 4,
                    style: TextStyle(
                      letterSpacing: 4,
                      color: g.ink,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(counterText: ''),
                  ),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorText!,
                    style: TextStyle(
                      color: g.coral,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  AscentButton.outlined(
                    label: 'Cancel',
                    compact: true,
                    onPressed: () => Navigator.pop(dialogCtx, false),
                  ),
                  AscentButton.primary(
                    key: const ValueKey('save_pin_button'),
                    label: 'Save PIN',
                    compact: true,
                    onPressed: () async {
                      final pin = pinController.text.trim();
                      final confirm = confirmController.text.trim();
                      if (pin.length < 4) {
                        setDialogState(
                          () => errorText = 'PIN must be 4 digits',
                        );
                        return;
                      }
                      if (pin != confirm) {
                        setDialogState(() => errorText = 'PINs do not match');
                        return;
                      }
                      final ok = await ref
                          .read(appLockProvider.notifier)
                          .setPin(pin);
                      if (ok && dialogCtx.mounted) {
                        Navigator.pop(dialogCtx, true);
                      }
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSecuritySection() {
    final g = context.glass;
    final lockState = ref.watch(appLockProvider);
    final notifier = ref.read(appLockProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: 'Privacy and security'),
        AscentCard(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'App lock',
                          style: AscentTextStyles.labelMedium.copyWith(
                            color: g.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Ask for your PIN or fingerprint when Ascent opens',
                          style: AscentTextStyles.captionMedium.copyWith(
                            color: g.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    key: const ValueKey('setting_app_lock_switch'),
                    value: lockState.isEnabled,
                    onChanged: (val) async {
                      HapticFeedback.lightImpact();
                      if (val && !lockState.hasMasterPin) {
                        final setPin = await _showSetPinDialog(context);
                        if (setPin == true) {
                          await notifier.toggleAppLock(true);
                        }
                      } else {
                        await notifier.toggleAppLock(val);
                      }
                    },
                  ),
                ],
              ),
              if (lockState.hasMasterPin) ...[
                const SizedBox(height: 8),
                Divider(color: g.line, height: 1),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => _showSetPinDialog(context, isChanging: true),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(AppIcons.password, size: 20, color: g.clay),
                            const SizedBox(width: 10),
                            Text(
                              'Change PIN',
                              style: AscentTextStyles.labelMedium.copyWith(
                                color: g.ink,
                              ),
                            ),
                          ],
                        ),
                        Icon(
                          AppIcons.chevronRight,
                          size: 20,
                          color: g.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Divider(color: g.line, height: 1),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notifications while locked',
                          style: AscentTextStyles.labelMedium.copyWith(
                            color: g.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Reminders still arrive while the app is locked',
                          style: AscentTextStyles.captionMedium.copyWith(
                            color: g.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    key: const ValueKey('setting_allow_notifications_switch'),
                    value: lockState.allowNotifications,
                    onChanged: (val) {
                      HapticFeedback.lightImpact();
                      notifier.setAllowNotifications(val);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(color: g.line, height: 1),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hide text on notifications',
                          style: AscentTextStyles.labelMedium.copyWith(
                            color: g.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Show “Reminder” instead of what it says',
                          style: AscentTextStyles.captionMedium.copyWith(
                            color: g.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    key: const ValueKey('setting_redact_notifications_switch'),
                    value: lockState.redactNotificationContent,
                    onChanged: (val) {
                      HapticFeedback.lightImpact();
                      notifier.setRedactContent(val);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s12),
        GroupedList(
          rows: [
            _linkRow(
              key: const ValueKey('settings_phone_access'),
              icon: AppIcons.shield,
              tint: g.actionInk,
              title: 'Phone access',
              subtitle: 'Notifications, location, bank SMS and more',
              onTap: () => context.push('/phone-access'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final profileAsync = ref.watch(userProfileStreamProvider);
    final themeMode = ref.watch(themeModeProvider);

    if (profileAsync.hasValue && profileAsync.value != null) {
      _initFromProfile(profileAsync.value);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _persistAndReturn();
      },
      child: AscentScaffold(
        title: 'Settings',
        showBackButton: true,
        onBack: _persistAndReturn,
        body: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s16,
            vertical: AppSpace.s8,
          ),
          children: [
            _SectionHeader(title: 'Profile'),
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your name',
                    style: AscentTextStyles.labelMedium
                        .copyWith(color: g.ink)
                        .merge(AppTypeRoles.typeRole8),
                  ),
                  const SizedBox(height: 6),
                  AppTextField(
                    controller: _nameController,
                    hintText: 'e.g. Alex Hunter',
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => _scheduleSave(),
                    onSubmitted: (_) => _saveProfile(),
                  ),
                  const SizedBox(height: 14),

                  Text(
                    'Date of birth',
                    style: AscentTextStyles.labelMedium
                        .copyWith(color: g.ink)
                        .merge(AppTypeRoles.typeRole8),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    key: const ValueKey('settings_dob_picker'),
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      final now = DateTime.now();
                      final picked = await showAscentDatePicker(
                        context: context,
                        initialDate: _dateOfBirth ?? DateTime(2000, 1, 1),
                        firstDate: DateTime(1900),
                        lastDate: now,
                        helpText: 'Date of birth',
                        quickPicks: false,
                      );
                      if (picked != null) {
                        setState(() => _dateOfBirth = picked);
                        _saveProfile();
                      }
                    },
                    borderRadius: AppGeometry.roundedr12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.s12,
                        vertical: AppSpace.s14,
                      ),
                      decoration: BoxDecoration(
                        color: g.recessed,
                        borderRadius: AppGeometry.roundedr12,
                        border: Border.all(
                          color: g.controlOutline,
                          width: AscentDimensions.controlOutlineWidth,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            AppIcons.cake,
                            size: 18,
                            color: _dateOfBirth != null ? g.clay : g.inkMuted,
                          ),
                          const SizedBox(width: AppSpace.s10),
                          Expanded(
                            child: Text(
                              _dateOfBirth != null
                                  ? DateFormat(
                                      'd MMMM yyyy',
                                    ).format(_dateOfBirth!)
                                  : 'Select date of birth',
                              style: AscentTextStyles.bodyMedium.copyWith(
                                color: _dateOfBirth != null
                                    ? g.ink
                                    : g.inkMuted,
                              ),
                            ),
                          ),
                          if (_dateOfBirth != null)
                            IconButton(
                              tooltip: 'Clear birth date',
                              icon: Icon(
                                AppIcons.close,
                                size: 16,
                                color: g.inkMuted,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                setState(() => _dateOfBirth = null);
                                _saveProfile();
                              },
                            )
                          else
                            Icon(
                              AppIcons.calendarToday,
                              size: 16,
                              color: g.inkMuted,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  Text(
                    'What you do',
                    style: AscentTextStyles.labelMedium
                        .copyWith(color: g.ink)
                        .merge(AppTypeRoles.typeRole8),
                  ),
                  const SizedBox(height: 6),
                  AppTextField(
                    controller: _roleController,
                    hintText: 'e.g. Creator, Student, Builder',
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => _scheduleSave(),
                    onSubmitted: (_) => _saveProfile(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s28),

            _SectionHeader(title: 'Assistant'),
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Assistant’s name',
                    style: AscentTextStyles.labelMedium
                        .copyWith(color: g.ink)
                        .merge(AppTypeRoles.typeRole8),
                  ),
                  const SizedBox(height: 10),
                  Consumer(
                    builder: (context, ref, _) {
                      final currentName = ref.watch(assistantNameProvider);
                      return _AssistantNameEditor(currentName: currentName);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s28),

            _SectionHeader(title: 'Appearance'),
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Light or dark',
                    style: AscentTextStyles.labelMedium
                        .copyWith(color: g.ink)
                        .merge(AppTypeRoles.typeRole2),
                  ),
                  const SizedBox(height: 12),
                  AscentSegmentedControl<ThemeMode>(
                    key: const ValueKey('settings_theme_mode'),
                    segments: const [
                      AscentSegment(value: ThemeMode.system, label: 'Auto'),
                      AscentSegment(value: ThemeMode.light, label: 'Light'),
                      AscentSegment(value: ThemeMode.dark, label: 'Dark'),
                    ],
                    selected: themeMode,
                    onChanged: (value) => ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(value),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s28),

            _buildNotificationsSection(),
            const SizedBox(height: AppSpace.s28),

            _buildSecuritySection(),
            const SizedBox(height: AppSpace.s28),

            _SectionHeader(title: 'Your data'),
            GroupedList(
              rows: [
                _linkRow(
                  key: const ValueKey('settings_backup'),
                  icon: AppIcons.backup,
                  tint: g.actionInk,
                  title: 'Backup & restore',
                  subtitle: 'Keep a copy of everything safe',
                  onTap: () => context.push('/backup'),
                ),
                GroupedRow(
                  key: const ValueKey('settings_reset'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.deleteForever,
                    color: g.coral,
                  ),
                  title: 'Reset all data',
                  subtitle: 'Erase everything on this phone and start over',
                  onTap: _confirmResetData,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s28),

            _SectionHeader(title: 'Help'),
            GroupedList(
              rows: [
                _linkRow(
                  key: const ValueKey('settings_tour'),
                  icon: AppIcons.autoAwesome,
                  tint: g.actionInk,
                  title: 'Show me around',
                  subtitle: 'A quick tour of what is where',
                  onTap: () => showMeAround(context),
                ),
                _linkRow(
                  key: const ValueKey('settings_replay_day_one_tutorial'),
                  icon: AppIcons.school,
                  tint: g.clay,
                  title: 'Replay the welcome',
                  subtitle: 'The first-day walkthrough again',
                  onTap: () => DayOneTutorialDialog.show(
                    context,
                    userName: _nameController.text.trim(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}

/// An iOS-style group title above a settings card.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.s4,
      AppSpace.s0,
      AppSpace.s4,
      AppSpace.s8,
    ),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: AscentTextStyles.label.copyWith(color: context.glass.inkMuted),
      ),
    ),
  );
}

class _Divider extends StatelessWidget {
  final Color color;

  const _Divider({required this.color});

  @override
  Widget build(BuildContext context) {
    return AppDivider(height: 20, thickness: 0.8, color: color);
  }
}

class _AssistantNameEditor extends ConsumerStatefulWidget {
  final String currentName;

  const _AssistantNameEditor({required this.currentName});

  @override
  ConsumerState<_AssistantNameEditor> createState() =>
      _AssistantNameEditorState();
}

class _AssistantNameEditorState extends ConsumerState<_AssistantNameEditor> {
  late final TextEditingController _controller;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentName);
  }

  @override
  void didUpdateWidget(covariant _AssistantNameEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentName != widget.currentName && !_isEditing) {
      _controller.text = widget.currentName;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                onChanged: (_) {
                  if (!_isEditing) setState(() => _isEditing = true);
                },
                decoration: InputDecoration(
                  prefixIcon: Icon(
                    AppIcons.psychology,
                    size: 20,
                    color: g.clay,
                  ),
                  hintText: 'e.g. Riya',
                  filled: true,
                  fillColor: g.recessed,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s12,
                    vertical: AppSpace.s14,
                  ),
                ),
                style: AscentTextStyles.bodyMedium
                    .copyWith(color: g.ink)
                    .merge(AppTypeRoles.typeRole8),
              ),
            ),
            const SizedBox(width: 8),
            AscentButton.primary(
              label: 'Update',
              compact: true,
              expanded: false,
              onPressed: () {
                final newName = _controller.text.trim();
                if (newName.isNotEmpty) {
                  ref.read(assistantNameProvider.notifier).setName(newName);
                  setState(() => _isEditing = false);
                  AscentSnackBar.show(
                    context,
                    message: 'Assistant renamed to $newName',
                    duration: const Duration(seconds: 2),
                  );
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: ['Riya', 'Aria', 'Jarvis', 'Nova'].map((preset) {
            final isSelected = widget.currentName == preset;
            return AppPill.choice(
              label: Text(preset),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  _controller.text = preset;
                  ref.read(assistantNameProvider.notifier).setName(preset);
                  setState(() => _isEditing = false);
                }
              },
              labelStyle: AscentTextStyles.labelSmall
                  .copyWith(
                    color: isSelected ? AppPalette.white : g.inkSecondary,
                  )
                  .merge(AppStateTypography.stateType6(state0: isSelected)),
              selectedColor: g.clay,
              backgroundColor: g.fill,
              side: BorderSide(color: isSelected ? g.clay : g.edge),
            );
          }).toList(),
        ),
      ],
    );
  }
}
