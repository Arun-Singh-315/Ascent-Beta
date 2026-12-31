import 'dart:async';

import 'package:ascent/app/theme/ascent_tokens.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:ascent/shared/widgets/ascent_dialog.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/database/app_database.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/security/app_lock_provider.dart';
import '../../core/security/owner_auth.dart';
import '../../core/services/haptics.dart';
import '../../core/validation/input_validators.dart';
import '../../features/home/widgets/day_one_tutorial_card.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_switch.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/row_chevron.dart';
import '../money/money_sources_screen.dart';
import '../you/you_screen.dart' show showMeAround;
import 'whats_new_sheet.dart';
import 'widgets/quiet_hours_row.dart';

/// Settings IA Hub (23 Dec 2026):
/// Compact Profile row → Live Search → 7 clean drill-down categories.
/// All phone permissions live under one roof (`Permissions`), assistant &
/// profile names require an explicit `Save` click (no auto-save), and
/// `What’s new` summarizes the latest update.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  String _version = '1.0.0';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() => _version = info.version);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _pushSubPage(String title, Widget Function(BuildContext) builder) {
    AscentHaptics.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => AscentScaffold(
          title: title,
          showFeatureHelp: false,
          body: builder(ctx),
        ),
      ),
    );
  }

  void _openProfile() => _pushSubPage('Profile', (_) => const _ProfilePage());

  void _openPersonalize() =>
      _pushSubPage('Personalize', (_) => const _PersonalizePage());

  void _openFeatures() =>
      _pushSubPage('Features', (_) => const _FeaturesPage());

  void _openSecurity() =>
      _pushSubPage('Privacy & security', (_) => const _SecurityPage());

  void _openData() => _pushSubPage(
    'Data',
    (_) => _DataPage(onReset: () => _confirmResetData()),
  );

  void _openHelp(String userName) =>
      _pushSubPage('Help', (_) => _HelpPage(userName: userName));

  Future<void> _confirmResetData() async {
    final authed = await verifyOwnerAuth(
      context,
      ref,
      reason: 'Confirm your identity before wiping all Ascent data.',
    );
    if (!authed || !mounted) return;
    final resetCtrl = TextEditingController();
    var canConfirm = false;
    try {
      await showAscentSheet<void>(
        context: context,
        framed: false,
        builder: (ctx) {
          final t = ctx.tokens;
          return StatefulBuilder(
            builder: (ctx, setLocal) => Container(
              padding: const EdgeInsets.all(AppSpace.s24),
              decoration: BoxDecoration(
                color: t.raised,
                borderRadius: const BorderRadius.vertical(
                  top: AppGeometry.radiusr24,
                ),
                border: Border(
                  top: BorderSide(color: t.danger.withValues(alpha: 0.35)),
                ),
              ),
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.warningAmber, color: t.danger, size: 32),
                    const SizedBox(height: 12),
                    Text(
                      'Reset all data?',
                      style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'This wipes all tasks, history, thoughts, logs, and resets onboarding. Type RESET below to confirm.',
                      textAlign: TextAlign.center,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppTextField(
                      key: const ValueKey('reset_confirm_input'),
                      controller: resetCtrl,
                      textCapitalization: TextCapitalization.characters,
                      hintText: 'Type RESET to unlock',
                      onChanged: (v) => setLocal(
                        () => canConfirm = v.trim().toUpperCase() == 'RESET',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: AscentButton.secondary(
                            label: 'Cancel',
                            expanded: true,
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AscentButton.destructive(
                            label: 'Reset everything',
                            expanded: true,
                            onPressed: !canConfirm
                                ? null
                                : () async {
                                    final nav = Navigator.of(ctx);
                                    nav.pop();
                                    final prefs = ref.read(
                                      sharedPreferencesProvider,
                                    );
                                    await prefs.clear();
                                    final db = ref.read(databaseProvider);
                                    await db.wipeAllUserData();
                                    try {
                                      await NotificationService.instance
                                          .cancelAll();
                                    } catch (_) {}
                                    ref.invalidate(appLockProvider);
                                    if (mounted) context.go('/onboarding');
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } finally {
      resetCtrl.dispose();
    }
  }

  List<_SearchEntry> _allSearchEntries(String userName) => [
    _SearchEntry(
      title: 'Profile & personal details',
      keywords: 'profile name birth dob role',
      category: 'Profile',
      icon: AppIcons.person,
      onTap: _openProfile,
    ),
    _SearchEntry(
      title: 'Make it yours',
      keywords:
          'appearance theme light dark font text size density motion touch',
      category: 'Personalize',
      icon: AppIcons.tune,
      onTap: () => context.push('/appearance'),
    ),
    _SearchEntry(
      title: 'Your Home',
      keywords: 'home cards layout order customize',
      category: 'Personalize',
      icon: AppIcons.dashboardCustomize,
      onTap: () => context.push('/home-layout'),
    ),
    _SearchEntry(
      title: 'Assistant name',
      keywords: 'assistant riya aria jarvis nova rename update save',
      category: 'Personalize',
      icon: AppIcons.psychology,
      onTap: _openPersonalize,
    ),
    _SearchEntry(
      title: 'Permissions',
      keywords:
          'permission notifications alarms battery contacts location sms payment gpay phonepe',
      category: 'Permissions',
      icon: AppIcons.shield,
      onTap: () => context.push('/phone-access'),
    ),
    _SearchEntry(
      title: 'Water reminders',
      keywords: 'hydration water alert reminder drink',
      category: 'Features',
      icon: AppIcons.waterDrop,
      onTap: () => context.push('/hydration'),
    ),
    _SearchEntry(
      title: 'Medicine & care reminders',
      keywords: 'medicine dose follow up health care',
      category: 'Features',
      icon: AppIcons.medication,
      onTap: () => context.push('/medicine'),
    ),
    _SearchEntry(
      title: 'Focus settings',
      keywords: 'focus timer duration ring',
      category: 'Features',
      icon: AppIcons.timer,
      onTap: () => context.push('/focus'),
    ),
    _SearchEntry(
      title: 'Bank SMS & payment alerts',
      keywords: 'money sms automatic gpay phonepe paytm bank',
      category: 'Features',
      icon: AppIcons.inbox,
      onTap: () => openMoneySources(context),
    ),
    _SearchEntry(
      title: 'Check-ins & quiet hours',
      keywords: 'check in morning evening briefing quiet hours',
      category: 'Features',
      icon: AppIcons.notificationsActive,
      onTap: _openFeatures,
    ),
    _SearchEntry(
      title: 'App lock & Master PIN',
      keywords: 'pin lock security fingerprint vault privacy notifications',
      category: 'Privacy & security',
      icon: AppIcons.lockOutline,
      onTap: _openSecurity,
    ),
    _SearchEntry(
      title: 'Backup & restore',
      keywords: 'backup cloud export restore data',
      category: 'Data',
      icon: AppIcons.backup,
      onTap: () => context.push('/backup'),
    ),
    _SearchEntry(
      title: 'Reset all data',
      keywords: 'wipe erase delete reset start over',
      category: 'Data',
      icon: AppIcons.deleteForever,
      onTap: _confirmResetData,
    ),
    _SearchEntry(
      title: 'What’s new',
      keywords: 'update changelog changes version release',
      category: 'Updates',
      icon: AppIcons.autoAwesome,
      onTap: () => WhatsNewSheet.show(context),
    ),
    _SearchEntry(
      title: 'Show me around',
      keywords: 'tour help guide tutorial welcome',
      category: 'Help',
      icon: AppIcons.school,
      onTap: () => _openHelp(userName),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final profile = ref.watch(userProfileStreamProvider).value;
    final name = (profile?.name ?? '').trim();
    final assistantName = ref.watch(assistantNameProvider).trim();
    final displayName = name.isEmpty ? 'Set up profile' : name;
    final initial = name.isEmpty ? null : name[0].toUpperCase();
    final themeMode = ref.watch(themeModeProvider);
    final themeLabel = switch (themeMode) {
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
      ThemeMode.system => 'System',
    };
    final lockOn = ref.watch(appLockProvider).isEnabled;
    final trimmed = _query.trim().toLowerCase();
    final hits = trimmed.isEmpty
        ? const <_SearchEntry>[]
        : _allSearchEntries(name)
              .where(
                (e) =>
                    e.title.toLowerCase().contains(trimmed) ||
                    e.category.toLowerCase().contains(trimmed) ||
                    e.keywords.contains(trimmed),
              )
              .toList();

    Widget valueBadge(String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: AscentTextStyles.meta.copyWith(
            color: t.labelTertiary,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(width: 4),
        const RowChevron(),
      ],
    );

    return AscentScaffold(
      title: 'Settings',
      showFeatureHelp: false,
      body: ListView(
        key: const ValueKey('settings_hub_list'),
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          AppSpace.s24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // Profile & Live Status Hero Card (zero empty half-screen void).
          AscentCard(
            key: const ValueKey('settings_profile_row'),
            padding: const EdgeInsets.all(AppSpace.s16),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _openProfile,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: t.actionTint,
                          border: Border.all(
                            color: t.action.withValues(alpha: 0.25),
                          ),
                        ),
                        child: initial == null
                            ? Icon(AppIcons.person, size: 24, color: t.action)
                            : Text(
                                initial,
                                style: AscentTextStyles.cardTitle.copyWith(
                                  color: t.action,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.cardTitle.copyWith(
                                color: t.label,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Assistant: ${assistantName.isEmpty ? 'Riya' : assistantName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const RowChevron(),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: t.separator),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickStatusTile(
                          icon: AppIcons.tune,
                          label: 'Theme',
                          value: themeLabel,
                          onTap: () {
                            AscentHaptics.selectionClick();
                            final next = switch (themeMode) {
                              ThemeMode.system => ThemeMode.light,
                              ThemeMode.light => ThemeMode.dark,
                              ThemeMode.dark => ThemeMode.system,
                            };
                            ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(next);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickStatusTile(
                          icon: AppIcons.lockOutline,
                          label: 'App lock',
                          value: lockOn ? 'On' : 'Off',
                          onTap: _openSecurity,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickStatusTile(
                          icon: AppIcons.shield,
                          label: 'Access',
                          value: 'Manage',
                          onTap: () => context.push('/phone-access'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s12),

          // Live search across all sub-settings
          AppTextField(
            key: const ValueKey('settings_search'),
            controller: _searchCtrl,
            hintText: 'Search settings…',
            prefixIcon: Icon(AppIcons.search, size: 18, color: t.labelTertiary),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: AppSpace.s16),

          if (trimmed.isNotEmpty) ...[
            if (hits.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s24),
                child: Text(
                  'No settings match “${_query.trim()}”.',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              )
            else
              GroupedList(
                rows: [
                  for (final h in hits)
                    GroupedRow(
                      title: h.title,
                      subtitle: h.category,
                      leading: GroupedRow.tile(context, h.icon),
                      trailing: const RowChevron(),
                      onTap: () {
                        AscentHaptics.selectionClick();
                        h.onTap();
                      },
                    ),
                ],
              ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                'PREFERENCES',
                style: AscentTextStyles.eyebrow.copyWith(
                  color: t.labelSecondary,
                ),
              ),
            ),
            GroupedList(
              rows: [
                GroupedRow(
                  key: const ValueKey('settings_cat_personalize'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.tune,
                    color: t.action,
                  ),
                  title: 'Personalize',
                  subtitle: 'Theme, font, Home cards & Assistant name',
                  trailing: valueBadge(themeLabel),
                  onTap: _openPersonalize,
                ),
                GroupedRow(
                  key: const ValueKey('settings_cat_features'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.dashboardCustomize,
                    color: t.think,
                  ),
                  title: 'Features',
                  subtitle: 'Water, Medicine, Focus, Check-ins & Bank SMS',
                  trailing: const RowChevron(),
                  onTap: _openFeatures,
                ),
                GroupedRow(
                  key: const ValueKey('settings_phone_access'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.shield,
                    color: t.warning,
                  ),
                  title: 'Permissions',
                  subtitle:
                      'Notifications, alarms, battery, location, SMS & alerts',
                  trailing: const RowChevron(),
                  onTap: () => context.push('/phone-access'),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s16),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                'SYSTEM & DATA',
                style: AscentTextStyles.eyebrow.copyWith(
                  color: t.labelSecondary,
                ),
              ),
            ),
            GroupedList(
              rows: [
                GroupedRow(
                  key: const ValueKey('settings_cat_security'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.lockOutline,
                    color: t.labelSecondary,
                  ),
                  title: 'Privacy & security',
                  subtitle: 'App lock, Master PIN & notification privacy',
                  trailing: valueBadge(lockOn ? 'On' : 'Off'),
                  onTap: _openSecurity,
                ),
                GroupedRow(
                  key: const ValueKey('settings_cat_data'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.backup,
                    color: t.action,
                  ),
                  title: 'Data',
                  subtitle: 'Backup & restore, reset all data',
                  trailing: const RowChevron(),
                  onTap: _openData,
                ),
                GroupedRow(
                  key: const ValueKey('settings_whats_new'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.autoAwesome,
                    color: t.success,
                  ),
                  title: 'What’s new',
                  subtitle: 'See latest updates & fixes',
                  trailing: valueBadge('v$_version'),
                  onTap: () => WhatsNewSheet.show(context),
                ),
                GroupedRow(
                  key: const ValueKey('settings_cat_help'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.school,
                    color: t.labelSecondary,
                  ),
                  title: 'Help',
                  subtitle: 'Quick tour & replay welcome',
                  trailing: const RowChevron(),
                  onTap: () => _openHelp(name),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s20),
            Center(
              child: Text(
                'Ascent · v$_version · Local-first & private',
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelTertiary,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickStatusTile extends StatelessWidget {
  const _QuickStatusTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.recessed,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: t.labelSecondary),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: t.label,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelTertiary,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchEntry {
  const _SearchEntry({
    required this.title,
    required this.keywords,
    required this.category,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String keywords;
  final String category;
  final IconData icon;
  final VoidCallback onTap;
}

// ---------------------------------------------------------------------------
// Profile sub-page (explicit Save — no auto-save)
// ---------------------------------------------------------------------------

class _ProfilePage extends ConsumerStatefulWidget {
  const _ProfilePage();

  @override
  ConsumerState<_ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<_ProfilePage> {
  final _nameCtrl = TextEditingController();
  final _roleCtrl = TextEditingController();
  DateTime? _dob;
  bool _loaded = false;
  bool _dirty = false;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _roleCtrl.dispose();
    super.dispose();
  }

  void _init(UserProfile? p) {
    if (p == null || _loaded) return;
    _loaded = true;
    _nameCtrl.text = p.name;
    _roleCtrl.text = p.targetRole;
    _dob = p.dateOfBirth;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final dao = ref.read(userProfileDaoProvider);
      final current = await dao.getProfile();
      await dao.upsertProfile(
        UserProfileTableCompanion(
          id: drift.Value(current?.id ?? 1),
          name: drift.Value(_nameCtrl.text.trim()),
          targetRole: drift.Value(_roleCtrl.text.trim()),
          targetCompanies: drift.Value(current?.targetCompanies ?? '[]'),
          interviewDate: drift.Value(current?.interviewDate),
          dateOfBirth: drift.Value(_dob),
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
      if (!mounted) return;
      AscentHaptics.lightImpact();
      setState(() {
        _dirty = false;
        _saving = false;
      });
      AscentSnackBar.success(context, message: 'Profile saved');
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        AscentSnackBar.error(
          context,
          message: 'Couldn’t save your profile. Try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final profile = ref.watch(userProfileStreamProvider).value;
    if (profile != null) _init(profile);

    return ListView(
      padding: const EdgeInsets.all(AppSpace.s16),
      children: [
        AscentCard(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Your name',
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
              const SizedBox(height: 6),
              AppTextField(
                key: const ValueKey('settings_profile_name'),
                controller: _nameCtrl,
                hintText: 'e.g. Alex Hunter',
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() => _dirty = true),
              ),
              const SizedBox(height: 14),
              Text(
                'Date of birth',
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
              const SizedBox(height: 6),
              InkWell(
                key: const ValueKey('settings_dob_picker'),
                borderRadius: AppGeometry.roundedr12,
                onTap: () async {
                  AscentHaptics.lightImpact();
                  final picked = await showAscentDatePicker(
                    context: context,
                    initialDate: _dob ?? DateTime(2000, 1, 1),
                    firstDate: DateTime(1900),
                    lastDate: DateTime.now(),
                    helpText: 'Date of birth',
                    quickPicks: false,
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _dob = picked;
                      _dirty = true;
                    });
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s12,
                    vertical: AppSpace.s14,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: AppGeometry.roundedr12,
                    border: Border.all(color: t.separator),
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.cake, size: 18, color: t.labelSecondary),
                      const SizedBox(width: AppSpace.s10),
                      Expanded(
                        child: Text(
                          _dob != null
                              ? DateFormat('d MMMM yyyy').format(_dob!)
                              : 'Select date of birth',
                          style: AscentTextStyles.row.copyWith(
                            color: _dob != null ? t.label : t.labelTertiary,
                          ),
                        ),
                      ),
                      if (_dob != null)
                        IconButton(
                          tooltip: 'Clear birth date',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            AppIcons.close,
                            size: 16,
                            color: t.labelSecondary,
                          ),
                          onPressed: () => setState(() {
                            _dob = null;
                            _dirty = true;
                          }),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'What you do',
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
              const SizedBox(height: 6),
              AppTextField(
                key: const ValueKey('settings_profile_role'),
                controller: _roleCtrl,
                hintText: 'e.g. Creator, Student, Builder',
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() => _dirty = true),
              ),
              const SizedBox(height: 20),
              AscentButton.primary(
                key: const ValueKey('settings_profile_save'),
                label: 'Save profile',
                expanded: true,
                loading: _saving,
                onPressed: _dirty ? _save : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Personalize sub-page (explicit Save for Assistant name — zero auto-save)
// ---------------------------------------------------------------------------

class _PersonalizePage extends ConsumerWidget {
  const _PersonalizePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final assistantName = ref.watch(assistantNameProvider);
    return ListView(
      padding: const EdgeInsets.all(AppSpace.s16),
      children: [
        GroupedList(
          rows: [
            GroupedRow(
              key: const ValueKey('settings_make_it_yours'),
              leading: GroupedRow.tile(context, AppIcons.tune, color: t.action),
              title: 'Make it yours',
              subtitle: 'Light or dark, text size, room, motion and touch',
              trailing: const RowChevron(),
              onTap: () => context.push('/appearance'),
            ),
            GroupedRow(
              key: const ValueKey('settings_home_layout'),
              leading: GroupedRow.tile(
                context,
                AppIcons.dashboardCustomize,
                color: t.action,
              ),
              title: 'Your Home',
              subtitle: 'Choose and order the cards on Home',
              trailing: const RowChevron(),
              onTap: () => context.push('/home-layout'),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s20),
        AscentCard(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Assistant’s name',
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
              const SizedBox(height: 4),
              Text(
                'Changes apply only when you press Save.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: 12),
              _AssistantNameEditor(currentName: assistantName),
            ],
          ),
        ),
      ],
    );
  }
}

class _AssistantNameEditor extends ConsumerStatefulWidget {
  const _AssistantNameEditor({required this.currentName});
  final String currentName;

  @override
  ConsumerState<_AssistantNameEditor> createState() =>
      _AssistantNameEditorState();
}

class _AssistantNameEditorState extends ConsumerState<_AssistantNameEditor> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.currentName,
  );
  bool _dirty = false;

  @override
  void didUpdateWidget(covariant _AssistantNameEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentName != widget.currentName && !_dirty) {
      _controller.text = widget.currentName;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncDirty() {
    final changed =
        _controller.text.trim().isNotEmpty &&
        _controller.text.trim() != widget.currentName;
    if (changed != _dirty) setState(() => _dirty = changed);
  }

  void _save() {
    final newName = _controller.text.trim();
    if (newName.isEmpty) return;
    AscentHaptics.lightImpact();
    ref.read(assistantNameProvider.notifier).setName(newName);
    setState(() => _dirty = false);
    AscentSnackBar.success(
      context,
      message: 'Saved — Assistant is now $newName',
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _controller.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          key: const ValueKey('assistant_name_input'),
          controller: _controller,
          hintText: 'Choose a name',
          onChanged: (_) => _syncDirty(),
          onSubmitted: (_) => _dirty ? _save() : null,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: ['Riya', 'Aria', 'Jarvis', 'Nova'].map((preset) {
            return AppChip(
              key: ValueKey('assistant_preset_$preset'),
              label: preset,
              isSelected: draft == preset,
              // Presets only fill the draft — nothing saves until Save is tapped.
              onTap: () {
                AscentHaptics.selectionClick();
                _controller.text = preset;
                _syncDirty();
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        AscentButton.primary(
          key: const ValueKey('assistant_name_save'),
          label: 'Save',
          expanded: true,
          onPressed: _dirty ? _save : null,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Features sub-page
// ---------------------------------------------------------------------------

class _FeaturesPage extends ConsumerWidget {
  const _FeaturesPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    return ListView(
      padding: const EdgeInsets.all(AppSpace.s16),
      children: [
        AscentCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s12,
            vertical: AppSpace.s8,
          ),
          child: Column(
            children: [
              AscentSwitchRow(
                key: const ValueKey('setting_checkin_switch'),
                title: 'Check-ins',
                helper:
                    'A silent brief at 8:00 am, a silent wrap at 8:30 pm, and one question when something you said you’d do is due.',
                value: ref.watch(thingsCheckInsEnabledProvider),
                onChanged: ref
                    .read(thingsCheckInsEnabledProvider.notifier)
                    .setEnabled,
              ),
              Divider(height: 1, color: t.separator),
              const QuietHoursRow(),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s16),
        GroupedList(
          rows: [
            GroupedRow(
              leading: GroupedRow.tile(
                context,
                AppIcons.waterDrop,
                color: t.water,
              ),
              title: 'Water reminders',
              subtitle: 'Open Hydration → tap the bell icon',
              trailing: const RowChevron(),
              onTap: () => context.push('/hydration'),
            ),
            GroupedRow(
              leading: GroupedRow.tile(
                context,
                AppIcons.medication,
                color: t.care,
              ),
              title: 'Medicine & care',
              subtitle: 'Manage prescriptions and follow-up reminders',
              trailing: const RowChevron(),
              onTap: () => context.push('/medicine'),
            ),
            GroupedRow(
              leading: GroupedRow.tile(context, AppIcons.timer, color: t.focus),
              title: 'Focus defaults',
              subtitle: 'Duration, auto-done & ring animation',
              trailing: const RowChevron(),
              onTap: () => context.push('/focus'),
            ),
            GroupedRow(
              leading: GroupedRow.tile(context, AppIcons.inbox, color: t.money),
              title: 'Bank SMS & payment alerts',
              subtitle: 'Automatic expense and ticket detection',
              trailing: const RowChevron(),
              onTap: () => openMoneySources(context),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Privacy & Security sub-page (preserves PIN & app lock logic verbatim)
// ---------------------------------------------------------------------------

class _SecurityPage extends ConsumerWidget {
  const _SecurityPage();

  Future<bool?> _showSetPinDialog(
    BuildContext context,
    WidgetRef ref, {
    bool isChanging = false,
  }) async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorText;

    try {
      return await showAscentFrostedDialog<bool>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final t = ctx.tokens;
            return AscentDialog(
              icon: AppIcons.lockOutline,
              title: isChanging ? 'Change PIN' : 'Set Master PIN',
              contentWidget: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Set a 4-digit PIN to secure your Ascent workspace.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppTextField(
                    key: const ValueKey('set_pin_input'),
                    controller: pinCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    hintText: 'New 4-digit PIN',
                  ),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: confirmCtrl,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    hintText: 'Confirm 4-digit PIN',
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: AscentTextStyles.meta.copyWith(color: t.danger),
                    ),
                  ],
                ],
              ),
              actions: [
                AscentButton.secondary(
                  label: 'Cancel',
                  compact: true,
                  onPressed: () => Navigator.pop(dialogCtx, false),
                ),
                AscentButton.primary(
                  key: const ValueKey('save_pin_button'),
                  label: 'Save PIN',
                  compact: true,
                  onPressed: () async {
                    final pin = pinCtrl.text.trim();
                    final confirm = confirmCtrl.text.trim();
                    final pinErr = validateMasterPin(pin);
                    if (pinErr != null) {
                      setDialogState(() => errorText = pinErr);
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
            );
          },
        ),
      );
    } finally {
      pinCtrl.dispose();
      confirmCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final lockState = ref.watch(appLockProvider);
    final notifier = ref.read(appLockProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(AppSpace.s16),
      children: [
        AscentCard(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'App lock',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Ask for your PIN or fingerprint when Ascent opens',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    key: const ValueKey('setting_app_lock_switch'),
                    value: lockState.isEnabled,
                    onChanged: (val) async {
                      AscentHaptics.lightImpact();
                      if (val && !lockState.hasMasterPin) {
                        final setPin = await _showSetPinDialog(context, ref);
                        if (!context.mounted) return;
                        if (setPin == true) {
                          await notifier.toggleAppLock(true);
                        }
                      } else if (!val && lockState.hasMasterPin) {
                        final ok = await verifyOwnerAuth(
                          context,
                          ref,
                          reason: 'Verify your identity to turn off App Lock.',
                        );
                        if (ok) await notifier.toggleAppLock(false);
                      } else {
                        await notifier.toggleAppLock(val);
                      }
                    },
                  ),
                ],
              ),
              if (lockState.hasMasterPin) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: t.separator),
                InkWell(
                  onTap: () async {
                    final ok = await verifyOwnerAuth(
                      context,
                      ref,
                      reason: 'Verify your current PIN to change it.',
                    );
                    if (!ok || !context.mounted) return;
                    await _showSetPinDialog(context, ref, isChanging: true);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Icon(AppIcons.password, size: 18, color: t.action),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Change PIN',
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                        ),
                        const RowChevron(),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Divider(height: 1, color: t.separator),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notifications while locked',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Reminders still arrive while the app is locked',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    key: const ValueKey('setting_allow_notifications_switch'),
                    value: lockState.allowNotifications,
                    onChanged: (val) => notifier.setAllowNotifications(val),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: t.separator),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hide text on notifications',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Show “Reminder” instead of what it says',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    key: const ValueKey('setting_redact_notifications_switch'),
                    value: lockState.redactNotificationContent,
                    onChanged: (val) => notifier.setRedactContent(val),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Data & Help sub-pages
// ---------------------------------------------------------------------------

class _DataPage extends StatelessWidget {
  const _DataPage({required this.onReset});
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ListView(
      padding: const EdgeInsets.all(AppSpace.s16),
      children: [
        GroupedList(
          rows: [
            GroupedRow(
              key: const ValueKey('settings_backup'),
              leading: GroupedRow.tile(
                context,
                AppIcons.backup,
                color: t.action,
              ),
              title: 'Backup & restore',
              subtitle: 'Keep a copy of everything safe',
              trailing: const RowChevron(),
              onTap: () => context.push('/backup'),
            ),
            GroupedRow(
              key: const ValueKey('settings_reset'),
              leading: GroupedRow.tile(
                context,
                AppIcons.deleteForever,
                color: t.danger,
              ),
              title: 'Reset all data',
              subtitle: 'Erase everything on this phone and start over',
              onTap: onReset,
            ),
          ],
        ),
      ],
    );
  }
}

class _HelpPage extends StatelessWidget {
  const _HelpPage({required this.userName});
  final String userName;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ListView(
      padding: const EdgeInsets.all(AppSpace.s16),
      children: [
        GroupedList(
          rows: [
            GroupedRow(
              key: const ValueKey('settings_tour'),
              leading: GroupedRow.tile(
                context,
                AppIcons.autoAwesome,
                color: t.action,
              ),
              title: 'Show me around',
              subtitle: 'A quick tour of what is where',
              trailing: const RowChevron(),
              onTap: () => showMeAround(context),
            ),
            GroupedRow(
              key: const ValueKey('settings_replay_day_one_tutorial'),
              leading: GroupedRow.tile(
                context,
                AppIcons.school,
                color: t.labelSecondary,
              ),
              title: 'Replay the welcome',
              subtitle: 'The first-day walkthrough again',
              trailing: const RowChevron(),
              onTap: () =>
                  DayOneTutorialDialog.show(context, userName: userName),
            ),
          ],
        ),
      ],
    );
  }
}
