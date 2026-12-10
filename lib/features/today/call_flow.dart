import '../../core/services/haptics.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/contacts/phone_contacts.dart';
import '../../core/database/app_database.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';

/// "Call mom": calls the saved person, or asks once who it is, saves them
/// on the to-do (so its reminder gets a Call button) and calls.
Future<void> callForTask(
  BuildContext context,
  WidgetRef ref, {
  required int taskId,
  required String title,
  bool change = false,
}) async {
  AscentHaptics.lightImpact();
  final db = ref.read(databaseProvider);
  final phone = ref.read(phoneContactsProvider);
  var who = change ? null : await db.taskDao.contactFor(taskId);
  if (who == null) {
    if (!context.mounted) return;
    final picked = await showAscentSheet<PhoneContact>(
      context: context,
      builder: (_) => _ChooseContact(name: callTarget(title) ?? title),
    );
    if (picked == null) return;
    await db.taskDao.setContact(taskId, picked.name, picked.phone);
    unawaited(_refreshReminders(db, taskId));
    who = await db.taskDao.contactFor(taskId);
    if (change) {
      if (context.mounted) {
        AscentSnackBar.success(
          context,
          message: 'Calls go to ${picked.name} now',
        );
      }
      return;
    }
  }
  if (who == null) return;
  await phone.call(who.phone);
}

/// The phone on a "Call mom" row, the same on Home and in Things: tap calls,
/// hold changes who. Nothing for a to-do that isn't a call.
class ActivityCallButton extends ConsumerWidget {
  const ActivityCallButton({
    super.key,
    required this.taskId,
    required this.title,
  });
  final int? taskId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = taskId;
    if (id == null || callTarget(title) == null) return const SizedBox.shrink();
    return GestureDetector(
      onLongPress: () =>
          callForTask(context, ref, taskId: id, title: title, change: true),
      child: Semantics(
        button: true,
        label: 'Call (hold to change who)',
        child: IconButton(
          icon: Icon(AppIcons.phoneCall, color: context.tokens.action),
          onPressed: () => callForTask(context, ref, taskId: id, title: title),
        ),
      ),
    );
  }
}

/// Reminders of this to-do get (or lose) their Call button.
Future<void> _refreshReminders(AppDatabase db, int taskId) async {
  final now = DateTime.now();
  for (final r in await db.reminderDao.getRemindersByTaskId(taskId)) {
    if (r.isActive && r.scheduledAt.isAfter(now)) {
      try {
        await scheduleReminderOnDevice(db, r);
      } catch (_) {}
    }
  }
}

/// Who to call: matches from your contacts (once you allow it), or the
/// phone's own contact picker, which needs no permission.
class _ChooseContact extends ConsumerStatefulWidget {
  const _ChooseContact({required this.name});
  final String name;

  @override
  ConsumerState<_ChooseContact> createState() => _ChooseContactState();
}

class _ChooseContactState extends ConsumerState<_ChooseContact> {
  bool? _allowed;
  List<PhoneContact>? _matches;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final phone = ref.read(phoneContactsProvider);
    final ok = await phone.granted();
    final found = ok ? await phone.search(widget.name) : const <PhoneContact>[];
    if (mounted) {
      setState(() {
        _allowed = ok;
        _matches = found;
      });
    }
  }

  Future<void> _allow() async {
    AscentHaptics.selectionClick();
    await ref.read(phoneContactsProvider).request();
    await _load();
  }

  Future<void> _pick() async {
    final c = await ref.read(phoneContactsProvider).pick();
    if (c != null && mounted) Navigator.of(context).pop(c);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final matches = _matches;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        AppSpace.s16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Who is ${_titleCase(widget.name)}?',
            style: AscentTextStyles.homeTitle.copyWith(color: t.label),
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            'Ascent saves the number on this to-do, so its reminder can call '
            'in one tap.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s16),
          if (_allowed == null)
            const Padding(
              padding: EdgeInsets.all(AppSpace.s16),
              child: Center(child: CupertinoActivityIndicator()),
            )
          else if (_allowed == false)
            AscentButton.primary(
              key: const ValueKey('call_allow_contacts'),
              label: 'Find in my contacts',
              icon: AppIcons.personOutline,
              expanded: true,
              onPressed: _allow,
            )
          else if (matches != null && matches.isNotEmpty)
            GroupedList(
              indent: 64,
              rows: [
                for (final c in matches)
                  GroupedRow(
                    key: ValueKey('call_match_${c.phone}'),
                    title: c.name,
                    subtitle: c.phone,
                    leading: GroupedRow.monogram(context, c.name),
                    trailing: Icon(AppIcons.phoneCall, color: t.action),
                    onTap: () => Navigator.of(context).pop(c),
                  ),
              ],
            )
          else
            Text(
              'No one called “${widget.name}” in your contacts.',
              key: const ValueKey('call_no_match'),
              textAlign: TextAlign.center,
              style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
            ),
          const SizedBox(height: AppSpace.s12),
          AscentButton.tonal(
            key: const ValueKey('call_pick_contact'),
            label: 'Choose someone else',
            icon: AppIcons.person,
            expanded: true,
            onPressed: _pick,
          ),
        ],
      ),
    );
  }
}

String _titleCase(String s) => s
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');
