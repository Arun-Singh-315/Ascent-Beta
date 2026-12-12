import '../../core/services/haptics.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/actions/open_apps.dart';
import '../../core/actions/thing_action.dart';
import '../../core/contacts/phone_contacts.dart';
import '../../core/database/app_database.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';

/// The person a to-do is about: the one saved on it, or (asked once) one
/// picked from contacts, then saved so its reminder can act in one tap.
/// [change] asks again. Null when nobody is picked.
Future<PhoneContact?> contactForTask(
  BuildContext context,
  WidgetRef ref, {
  required int taskId,
  required String title,
  bool change = false,
}) async {
  final db = ref.read(databaseProvider);
  final saved = change ? null : await db.taskDao.contactFor(taskId);
  if (saved != null) return (name: saved.name, phone: saved.phone);
  if (!context.mounted) return null;
  final name = thingActionFor(title)?.target ?? callTarget(title) ?? title;
  final picked = await showAscentSheet<PhoneContact>(
    context: context,
    builder: (_) => _ChooseContact(name: name),
  );
  if (picked == null) return null;
  await db.taskDao.setContact(taskId, picked.name, picked.phone);
  unawaited(_refreshReminders(db, taskId));
  if (change && context.mounted) {
    AscentSnackBar.success(context, message: 'Now ${picked.name}');
  }
  return picked;
}

/// "Call mom": calls the saved person, or asks once who it is first.
Future<void> callForTask(
  BuildContext context,
  WidgetRef ref, {
  required int taskId,
  required String title,
  bool change = false,
}) => runThingAction(
  context,
  ref,
  taskId: taskId,
  title: title,
  action: ThingAction(
    ThingActionKind.call,
    label: 'Call',
    target: callTarget(title),
  ),
  change: change,
);

/// Does a to-do's action ([thingActionFor]): calls, opens the chat, the
/// video, the song, the map or the app. A person is asked for once.
Future<void> runThingAction(
  BuildContext context,
  WidgetRef ref, {
  required int? taskId,
  required String title,
  required ThingAction action,
  bool change = false,
}) async {
  AscentHaptics.lightImpact();
  PhoneContact? who;
  final person =
      action.kind == ThingActionKind.call ||
      action.kind == ThingActionKind.message;
  if (person) {
    if (taskId == null) return;
    who = await contactForTask(
      context,
      ref,
      taskId: taskId,
      title: title,
      change: change,
    );
    if (who == null || change) return;
  }
  final done = await openThing(
    ref.read(openAppsProvider),
    ref.read(phoneContactsProvider),
    action,
    title: title,
    who: who,
  );
  if (!done && context.mounted) {
    AscentSnackBar.show(context, message: 'Couldn’t open that on this phone.');
  }
}

/// The icon for an action's button.
IconData thingActionIcon(ThingAction a) => switch (a.kind) {
  ThingActionKind.call => AppIcons.phoneCall,
  ThingActionKind.message => AppIcons.whatsapp,
  ThingActionKind.email => AppIcons.envelope,
  ThingActionKind.watch => AppIcons.youtube,
  ThingActionKind.link =>
    a.label == 'Watch' ? AppIcons.youtube : AppIcons.openInNew,
  ThingActionKind.listen =>
    a.uri?.scheme == 'spotify' ? AppIcons.spotify : AppIcons.musicNotes,
  ThingActionKind.directions => AppIcons.mapPin,
  ThingActionKind.app => AppIcons.appWindow,
};

/// The one-tap action on a to-do row, the same on Home and in Things:
/// "Call mom" calls, "Watch Dune" opens YouTube, "Go to Phoenix mall"
/// opens directions. For calls and chats, hold to change who. Nothing for a
/// plain to-do.
class ThingActionButton extends ConsumerWidget {
  const ThingActionButton({
    super.key,
    required this.taskId,
    required this.title,
    this.notes,
  });
  final int? taskId;
  final String title;
  final String? notes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = taskId;
    final action = thingActionFor(title, notes: notes);
    if (id == null || action == null) return const SizedBox.shrink();
    final person =
        action.kind == ThingActionKind.call ||
        action.kind == ThingActionKind.message;
    void run({bool change = false}) => runThingAction(
      context,
      ref,
      taskId: id,
      title: title,
      action: action,
      change: change,
    );
    return GestureDetector(
      onLongPress: person ? () => run(change: true) : null,
      child: Semantics(
        button: true,
        label: person ? '${action.label} (hold to change who)' : action.label,
        child: IconButton(
          icon: Icon(thingActionIcon(action), color: context.tokens.action),
          onPressed: run,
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
            'Ascent saves the number on this to-do, so it can call or message '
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
