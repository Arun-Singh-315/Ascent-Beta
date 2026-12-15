import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/app/app_navigation.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/scroll_card.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import 'widgets/in_app_reminder_dialog.dart';
import 'widgets/ios_reminder_dialog.dart';
import 'reminder_action_ui.dart';
import 'package:drift/drift.dart' as drift;
import '../../core/services/quick_add_parser.dart';
import '../../shared/widgets/app_input_bar.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_spotlight.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import '../../core/providers/settings_provider.dart';
import 'package:flutter/material.dart';

import '../../core/reminders/reminder_repeat.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../app/theme/glass_theme.dart';
import '../../shared/widgets/feature_guide.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/empty_state.dart';
import 'package:go_router/go_router.dart';
import '../plans/widgets/plan_detail_sheet.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';

class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key, this.initialReminderId});
  final int? initialReminderId;

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  bool _notificationsEnabled = true;
  int _selectedTab = 0; // 0: Active, 1: Completed
  final Set<String> _collapsedSections = <String>{};

  /// A long overdue pile shows its first few rows until asked for all.
  bool _overdueExpanded = false;
  static const _overduePreview = 3;
  @override
  void initState() {
    super.initState();
    _checkNotificationPermission();
    _scheduleTarget();
  }

  @override
  void didUpdateWidget(covariant RemindersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialReminderId != widget.initialReminderId) {
      _scheduleTarget();
    }
  }

  /// The reminder a tap elsewhere asked for, until it has been lit.
  int? _lit;
  bool _litBuilt = false;
  final _listScroll = ScrollController();

  /// Goes to the tapped reminder's tab, scrolls to it and lights it.
  void _scheduleTarget() {
    final id = widget.initialReminderId;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final row = await ref.read(reminderDaoProvider).getReminderById(id);
      if (!mounted || widget.initialReminderId != id) return;
      if (row == null) {
        AscentSnackBar.error(
          context,
          message: 'This reminder is no longer available.',
        );
      } else if (!_listed(row)) {
        // Dose alarms aren't in this list, so they open on their own.
        InAppReminderDialog.show(context, row, isPreview: true);
      } else {
        _litBuilt = false;
        setState(() {
          _lit = id;
          _selectedTab = row.isActive ? 0 : 1;
          _collapsedSections.clear();
          _overdueExpanded = true;
        });
        await ref.read(allRemindersProvider.future);
        if (mounted) {
          await AscentSpotlight.reveal(_listScroll, () => _litBuilt);
        }
      }
    });
  }

  static bool _listed(Reminder r) =>
      !r.title.startsWith('Did you do it?') &&
      !MedicineService.isDoseReminder(r.title, r.linkedTaskId);

  Future<void> _checkNotificationPermission() async {
    final enabled = await NotificationService.instance
        .areNotificationsEnabled();
    if (mounted) {
      setState(() => _notificationsEnabled = enabled);
    }
  }

  bool _syncingAlerts = false;
  Future<void> _syncAlerts() async {
    if (_syncingAlerts) return;
    setState(() => _syncingAlerts = true);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final result = await ReminderAlertSync.device(ref.read(databaseProvider))
          .sync(
            replaceAll: prefs.getBool('ascent_restore_alert_sync_v1') ?? false,
          );
      if (result.complete) await prefs.remove('ascent_restore_alert_sync_v1');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AscentSnackBar.build(context, content: Text(result.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AscentSnackBar.build(
            context,
            content: Text('Could not verify reminder alerts. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _syncingAlerts = false);
    }
  }

  Future<void> _openAddEditReminderSheet([
    Reminder? existing,
    DateTime? initialDate,
  ]) async {
    final result = await showIOSReminderDialog(
      context,
      existing: existing,
      initialDate: initialDate,
    );
    if (result != null && mounted) {
      ref.invalidate(allRemindersProvider);
      ref.invalidate(nextUpcomingReminderProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        AscentSnackBar.build(
          context,
          content: Text(
            existing == null ? 'Reminder scheduled' : 'Reminder updated',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _more() async {
    final action = await showAscentActionMenu<String>(
      context: context,
      title: 'Reminders',
      actions: [
        const AscentAction(
          'things',
          'Open Things',
          AppIcons.dashboardCustomize,
        ),
        const AscentAction('plans', 'Routines', AppIcons.eventRepeat),
        AscentAction(
          'sync',
          _syncingAlerts ? 'Syncing alerts…' : 'Sync reminder alerts',
          AppIcons.sync,
        ),
        const AscentAction('help', 'How this works', AppIcons.helpOutline),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'things':
        context.open('/things');
      case 'plans':
        context.push('/plans');
      case 'sync':
        if (!_syncingAlerts) await _syncAlerts();
      case 'help':
        showFeatureGuide(context, 'Reminders & Alerts');
    }
  }

  // Quick add ---------------------------------------------------------------

  final _quick = TextEditingController();

  @override
  void dispose() {
    _quick.dispose();
    super.dispose();
  }

  /// "Pay rent tomorrow 9am" → a reminder at that time; with no time, the
  /// next half hour today (9:00 on other days). Undo removes it.
  Future<void> _quickAdd() async {
    final text = _quick.text.trim();
    if (text.isEmpty) return;
    final now = DateTime.now();
    final parsed = parseQuickAdd(text, now);
    final title = parsed.title.trim().isEmpty ? text : parsed.title.trim();
    final day = parsed.day ?? DateTime(now.year, now.month, now.day);
    DateTime at;
    if (parsed.hour != null) {
      at = DateTime(
        day.year,
        day.month,
        day.day,
        parsed.hour!,
        parsed.minute ?? 0,
      );
    } else if (DateTime(
      day.year,
      day.month,
      day.day,
    ).isAfter(DateTime(now.year, now.month, now.day))) {
      at = DateTime(day.year, day.month, day.day, 9);
    } else {
      final next = now.add(Duration(minutes: 30 - now.minute % 30));
      at = DateTime(next.year, next.month, next.day, next.hour, next.minute);
    }
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    final db = ref.read(databaseProvider);
    try {
      final id = await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: title,
          scheduledAt: at,
          alertSyncPending: const drift.Value(true),
        ),
      );
      _quick.clear();
      AscentHaptics.lightImpact();
      try {
        await ReminderAlertSync.device(db).sync(ids: [id], onlyPending: true);
      } catch (_) {}
      if (!mounted) return;
      showUndoSnackbar(
        context,
        message: 'Reminder set for ${DateFormat('EEE h:mm a').format(at)}',
        onUndo: () async {
          await (db.update(
            db.reminderTable,
          )..where((r) => r.id.equals(id))).write(
            const ReminderTableCompanion(
              isActive: drift.Value(false),
              alertSyncPending: drift.Value(true),
            ),
          );
          await db.reminderDao.deleteReminder(id);
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not set the reminder.');
      }
    }
  }

  Future<void> _finishReminder(Reminder row) async {
    await runReminderAction(context, ref, row, ReminderRowAction.done);
  }

  Future<void> _snoozeReminder(Reminder row) async {
    await runReminderAction(context, ref, row, ReminderRowAction.snooze);
  }

  Future<void> _confirmDeleteReminder(Reminder row) async {
    final confirmed = await AscentDialog.confirm(
      context: context,
      title: 'Delete this reminder?',
      content:
          'Are you sure you want to delete "${row.title}"? You can undo this immediately afterwards.',
      confirmLabel: 'Delete',
      cancelLabel: 'Keep reminder',
      isDestructive: true,
      icon: AppIcons.deleteOutline,
    );
    if (confirmed == true && mounted) {
      await runReminderAction(context, ref, row, ReminderRowAction.delete);
    }
  }

  Widget _notificationPermissionNotice() {
    final g = context.glass;
    return AppCard(
      key: const ValueKey('reminder_notification_permission'),
      margin: const EdgeInsets.only(bottom: AppSpace.s16),
      padding: const EdgeInsets.all(AppSpace.s14),
      nightDecoration: BoxDecoration(
        color: g.amberSoft,
        borderRadius: AppGeometry.roundedr16,
        border: Border.all(color: g.amber.withValues(alpha: .3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.notificationsOff, color: g.amber, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notifications disabled',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: g.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Allow notifications to receive scheduled alerts on this phone.',
                      style: TextStyle(color: g.inkMuted, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                AscentHaptics.lightImpact();
                await NotificationService.instance.requestPermissions();
                await _checkNotificationPermission();
                if (_notificationsEnabled) await _syncAlerts();
              },
              child: const Text('Enable notifications'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final remindersAsync = ref.watch(allRemindersProvider);
    return _buildScreen(context, remindersAsync);
  }

  Widget _buildScreen(
    BuildContext context,
    AsyncValue<List<Reminder>> remindersAsync,
  ) {
    final g = context.glass;
    return AscentScaffold(
      title: 'Reminders',
      actions: [
        // One calendar for everything (docs/PRODUCT.md §5.2): Things' Calendar.
        IconButton(
          key: const ValueKey('reminders_open_calendar'),
          tooltip: 'Calendar',
          icon: const Icon(AppIcons.calendarMonth),
          onPressed: () {
            AscentHaptics.selectionClick();
            context.push('/calendar');
          },
        ),
        IconButton(
          key: const ValueKey('reminders_more'),
          tooltip: 'More',
          icon: const Icon(AppIcons.moreHoriz),
          onPressed: _more,
        ),
      ],
      // Quick add at the thumb: type it, send it. "+" opens the full form.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s8,
            AppSpace.s16,
            AppSpace.s12,
          ),
          child: AppInputBar(
            key: const ValueKey('reminders_quick_add'),
            controller: _quick,
            hint: 'e.g. Pay rent tomorrow 9am',
            singleLine: true,
            submitTooltip: 'Set reminder',
            leadingIcon: AppIcons.add,
            leadingTooltip: 'More options',
            onLeadingTap: () => _openAddEditReminderSheet(),
            onSubmit: _quickAdd,
          ),
        ),
      ),
      // Content fades out above the quick add instead of a hard cut.
      body: ScrollEdgeFade(
        child: remindersAsync.when(
          data: (allReminders) {
            // Dose alarms live in Your care; here they would bury the
            // user's own reminders under hundreds of medicine rows.
            final reminders = allReminders.where(_listed).toList();
            if (reminders.isEmpty) {
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s16,
                  AppSpace.s16,
                  100 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (!_notificationsEnabled) _notificationPermissionNotice(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.s16),
                    child: Row(
                      children: [
                        Expanded(
                          child: AscentSegmentedControl<int>(
                            segments: const [
                              AscentSegment(value: 0, label: 'Active'),
                              AscentSegment(value: 1, label: 'Completed'),
                            ],
                            selected: _selectedTab,
                            onChanged: (val) {
                              AscentHaptics.selectionClick();
                              setState(() => _selectedTab = val);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                  EmptyState(
                    icon: AppIcons.notificationsNone,
                    title: 'Nothing to remember yet',
                    subtitle:
                        'Add a reminder for anything you don\'t want to forget.',
                    actionLabel: 'Add a reminder',
                    onAction: () => _openAddEditReminderSheet(),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: AscentButton.ghost(
                      label: 'Open calendar',
                      icon: AppIcons.calendarMonth,
                      compact: true,
                      onPressed: () => context.push('/calendar'),
                    ),
                  ),
                ],
              );
            }

            final now = DateTime.now();
            final startOfToday = DateTime(now.year, now.month, now.day);
            final endOfToday = DateTime(
              now.year,
              now.month,
              now.day,
              23,
              59,
              59,
              999,
            );
            final startOfTomorrow = startOfToday.add(const Duration(days: 1));
            final endOfTomorrow = endOfToday.add(const Duration(days: 1));
            final endOfWeek = startOfToday.add(const Duration(days: 7));

            final overdueReminders =
                reminders
                    .where((r) => r.isActive && r.scheduledAt.isBefore(now))
                    .toList()
                  ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
            final todayReminders =
                reminders
                    .where(
                      (r) =>
                          r.isActive &&
                          !r.scheduledAt.isBefore(now) &&
                          r.scheduledAt.isAfter(
                            startOfToday.subtract(const Duration(seconds: 1)),
                          ) &&
                          r.scheduledAt.isBefore(startOfTomorrow),
                    )
                    .toList()
                  ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

            final tomorrowReminders =
                reminders
                    .where(
                      (r) =>
                          r.isActive &&
                          r.scheduledAt.isAfter(endOfToday) &&
                          r.scheduledAt.isBefore(
                            endOfTomorrow.add(const Duration(milliseconds: 1)),
                          ),
                    )
                    .toList()
                  ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

            final thisWeekReminders =
                reminders
                    .where(
                      (r) =>
                          r.isActive &&
                          r.scheduledAt.isAfter(endOfTomorrow) &&
                          r.scheduledAt.isBefore(endOfWeek),
                    )
                    .toList()
                  ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

            final laterReminders =
                reminders
                    .where(
                      (r) =>
                          r.isActive &&
                          r.scheduledAt.isAfter(
                            endOfWeek.subtract(const Duration(milliseconds: 1)),
                          ),
                    )
                    .toList()
                  ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

            final pastReminders = reminders.where((r) => !r.isActive).toList()
              ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));

            final segments = Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.s16),
              child: Row(
                children: [
                  Expanded(
                    child: AscentSegmentedControl<int>(
                      segments: [
                        AscentSegment(
                          value: 0,
                          label: _count(
                            'Active',
                            reminders.where((r) => r.isActive).length,
                          ),
                        ),
                        AscentSegment(
                          value: 1,
                          label: _count('Completed', pastReminders.length),
                        ),
                      ],
                      selected: _selectedTab,
                      onChanged: (val) {
                        AscentHaptics.selectionClick();
                        setState(() => _selectedTab = val);
                      },
                    ),
                  ),
                ],
              ),
            );
            final listGroups = _selectedTab == 0
                ? [
                    ('Overdue', overdueReminders, g.coral, AppIcons.schedule),
                    ('Today', todayReminders, g.amber, AppIcons.today),
                    (
                      'Tomorrow',
                      tomorrowReminders,
                      g.inkSecondary,
                      AppIcons.event,
                    ),
                    (
                      'This Week',
                      thisWeekReminders,
                      g.inkSecondary,
                      AppIcons.dateRange,
                    ),
                    (
                      'Upcoming & Later',
                      laterReminders,
                      g.inkMuted,
                      AppIcons.calendarMonth,
                    ),
                  ]
                : [
                    (
                      'Completed & Past',
                      pastReminders,
                      g.sage,
                      AppIcons.history,
                    ),
                  ];
            // The list lives in one card that fills the screen below the
            // segments and scrolls inside; the screen itself stays still.
            if (listGroups.any((x) => x.$2.isNotEmpty)) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s16,
                  AppSpace.s16,
                  AppSpace.s8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_notificationsEnabled) _notificationPermissionNotice(),
                    segments,
                    Expanded(
                      child: _reminderListCard(
                        listGroups,
                        upcoming: _selectedTab == 0,
                        fill: true,
                      ),
                    ),
                  ],
                ),
              );
            }

            return ListView(
              padding: EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s16,
                AppSpace.s16,
                100 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (!_notificationsEnabled) _notificationPermissionNotice(),

                segments,

                if (_selectedTab == 0) ...[
                  _reminderListCard([
                    ('Overdue', overdueReminders, g.coral, AppIcons.schedule),
                    ('Today', todayReminders, g.amber, AppIcons.today),
                    (
                      'Tomorrow',
                      tomorrowReminders,
                      g.inkSecondary,
                      AppIcons.event,
                    ),
                    (
                      'This Week',
                      thisWeekReminders,
                      g.inkSecondary,
                      AppIcons.dateRange,
                    ),
                    (
                      'Upcoming & Later',
                      laterReminders,
                      g.inkMuted,
                      AppIcons.calendarMonth,
                    ),
                  ], upcoming: true),
                  if (overdueReminders.isEmpty &&
                      todayReminders.isEmpty &&
                      tomorrowReminders.isEmpty &&
                      thisWeekReminders.isEmpty &&
                      laterReminders.isEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.s36,
                      ),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(AppIcons.taskAlt, size: 40, color: g.clay),
                            const SizedBox(height: 12),
                            Text(
                              'No active reminders',
                              style: AscentTextStyles.headlineMedium
                                  .copyWith(color: g.ink)
                                  .merge(AppTypeRoles.typeRole9),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Completed reminders stay in the Completed tab. Tasks have their own completion status.',
                              style: AscentTextStyles.bodySmall.copyWith(
                                color: g.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ] else ...[
                  // Tab 1: Completed Reminders displayed immediately at the top without scrolling
                  if (pastReminders.isNotEmpty) ...[
                    _reminderListCard([
                      (
                        'Completed & Past',
                        pastReminders,
                        g.sage,
                        AppIcons.history,
                      ),
                    ], upcoming: false),
                  ] else ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.s36,
                      ),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              AppIcons.historyToggleOff,
                              size: 40,
                              color: g.inkMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No completed reminders yet',
                              style: AscentTextStyles.headlineMedium
                                  .copyWith(color: g.ink)
                                  .merge(AppTypeRoles.typeRole9),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Reminders you finish will appear here.',
                              style: AscentTextStyles.bodySmall.copyWith(
                                color: g.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            );
          },
          loading: () => const ListSkeleton(),
          error: (err, stack) => Center(
            child: Text('Error: $err', style: TextStyle(color: g.inkMuted)),
          ),
        ),
      ),
    );
  }

  /// Every reminder group in one card: small section labels, flat rows,
  /// built lazily and scrolling inside the card when the list is long.
  Widget _reminderListCard(
    List<(String, List<Reminder>, Color, IconData)> groups, {
    required bool upcoming,
    bool fill = false,
  }) {
    final entries = <Object>[];
    for (final group in groups) {
      if (group.$2.isEmpty) continue;
      entries.add(group);
      if (!_collapsedSections.contains(group.$1)) {
        final capped =
            upcoming &&
            group.$1 == 'Overdue' &&
            !_overdueExpanded &&
            group.$2.length > _overduePreview + 2;
        for (final r in capped ? group.$2.take(_overduePreview) : group.$2) {
          entries.add((r, group.$3));
        }
        if (capped) entries.add(group.$2.length - _overduePreview);
      }
    }
    if (entries.isEmpty) return const SizedBox.shrink();
    return ScrollCard(
      key: ValueKey('reminders_list_card_$upcoming'),
      fill: fill,
      controller: fill ? _listScroll : null,
      itemCount: entries.length,
      dividerIndent: 54,
      itemBuilder: (context, i) {
        final e = entries[i];
        if (e is (String, List<Reminder>, Color, IconData)) {
          final collapsed = _collapsedSections.contains(e.$1);
          return ScrollCardSection(
            key: ValueKey('reminders_section_${e.$1}'),
            title: e.$1,
            count: e.$2.length,
            icon: e.$4,
            color: e.$3,
            collapsed: collapsed,
            onTap: () {
              AscentHaptics.selectionClick();
              setState(() {
                if (collapsed) {
                  _collapsedSections.remove(e.$1);
                } else {
                  _collapsedSections.add(e.$1);
                }
              });
            },
          );
        }
        if (e is int) {
          return ScrollCardMoreRow(
            key: const ValueKey('reminders_overdue_more'),
            label: 'Show $e more overdue',
            onTap: () {
              AscentHaptics.selectionClick();
              setState(() => _overdueExpanded = true);
            },
          );
        }
        final (r, color) = e as (Reminder, Color);
        final tile = _buildReminderTile(r, isUpcoming: upcoming, accent: color);
        if (r.id != _lit) return tile;
        _litBuilt = true;
        return AscentSpotlight(
          on: true,
          onDone: () => setState(() => _lit = null),
          child: tile,
        );
      },
    );
  }

  static final _rowTime = DateFormat('EEE, MMM d • h:mm a');

  /// Opens a reminder: its plan when it belongs to one (checked exactly at
  /// tap time, including one-time managed plans), otherwise the editor.
  Future<void> _openReminder(Reminder reminder, String? knownPlanId) async {
    var planId = knownPlanId;
    planId ??=
        (await ref.read(reminderDaoProvider).getReminderProtection(reminder.id))
            ?.planId;
    if (!mounted) return;
    if (planId != null) {
      showPlanDetailSheet(context, planId);
    } else {
      _openAddEditReminderSheet(reminder);
    }
  }

  Widget _buildReminderTile(
    Reminder reminder, {
    required bool isUpcoming,
    required Color accent,
  }) {
    final g = context.glass;
    final isOverdue =
        reminder.isActive && reminder.scheduledAt.isBefore(DateTime.now());
    final formattedTime = [
      _rowTime.format(reminder.scheduledAt),
      ?repeatName(reminder.repeatRule),
    ].join(' · ');
    // One shared map for the whole list; no per-row lookups while scrolling.
    final protection = ref.watch(
      reminderPlanLabelsProvider.select((m) => m.value?[reminder.id]),
    );

    return Dismissible(
      key: ValueKey(reminder.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await _confirmDeleteReminder(reminder);
        return false;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpace.s20),
        decoration: BoxDecoration(color: g.coralSoft),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Delete',
              style: TextStyle(color: g.coral, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Icon(AppIcons.delete, color: g.coral),
          ],
        ),
      ),
      // A flat row inside the list card: no card of its own.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _openReminder(reminder, protection?.planId),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Leading Circular Action Target (Apple Reminders Style)
                Semantics(
                  button: true,
                  label: reminder.isActive ? 'Mark done' : 'Completed',
                  child: InkResponse(
                    onTap: reminder.isActive
                        ? () {
                            AscentHaptics.mediumImpact();
                            _finishReminder(reminder);
                          }
                        : null,
                    radius: 20,
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: reminder.isActive
                            ? Colors.transparent
                            : accent.withValues(alpha: 0.15),
                        border: Border.all(
                          color: reminder.isActive
                              ? (isOverdue ? g.coral : accent)
                              : g.line,
                          width: 1.6,
                        ),
                      ),
                      child: reminder.isActive
                          ? null
                          : Icon(AppIcons.check, size: 15, color: accent),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Reminder Content (Title & Metadata)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reminder.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isUpcoming ? g.ink : g.inkMuted,
                          fontSize: 16,
                          fontWeight: isUpcoming
                              ? FontWeight.w600
                              : FontWeight.w500,
                          height: 1.35,
                          decoration: isUpcoming
                              ? null
                              : TextDecoration.lineThrough,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (protection != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: g.claySoft,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Part of ${protection.planTitle}',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: g.clay,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (reminder.alarmEnabled)
                            Icon(
                              AppIcons.alarm,
                              size: 13,
                              color: isOverdue ? g.coral : g.inkMuted,
                            ),
                          Text(
                            formattedTime,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: isOverdue
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isOverdue ? g.coral : g.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Trailing 3-dots Menu for Full Options
                PopupMenuButton<String>(
                  icon: Icon(AppIcons.moreVert, size: 20, color: g.inkMuted),
                  tooltip: 'Reminder actions',
                  onSelected: (val) {
                    if (val == 'done') {
                      _finishReminder(reminder);
                      return;
                    }
                    if (val == 'snooze') {
                      _snoozeReminder(reminder);
                      return;
                    }
                    if (val == 'edit') {
                      _openReminder(reminder, protection?.planId);
                    } else if (val == 'delete') {
                      _confirmDeleteReminder(reminder);
                    }
                  },
                  itemBuilder: (context) => [
                    if (reminder.isActive)
                      const PopupMenuItem(
                        value: 'done',
                        child: Text('Mark done'),
                      ),
                    if (reminder.isActive)
                      const PopupMenuItem(
                        value: 'snooze',
                        child: Text('Snooze 10 min'),
                      ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(AppIcons.edit, size: 16),
                          SizedBox(width: 8),
                          Text('Edit'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(AppIcons.delete, size: 16, color: g.coral),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(color: g.coral)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _count(String label, int n) => n > 0 ? '$label $n' : label;
