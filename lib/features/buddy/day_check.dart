import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/buddy/day_state.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'buddy_pulse_card.dart';

/// The icon for a rest day, the same on Home and in the calendar.
IconData restIcon(DayKind kind) => switch (kind) {
  DayKind.fever || DayKind.unwell => AppIcons.thermostat,
  DayKind.tired => AppIcons.bedtime,
  DayKind.busy => AppIcons.eventBusy,
  DayKind.off || DayKind.ok => AppIcons.spa,
};

/// "What's going on?": why the day is off. [keep] adds "I'm on it, keep my
/// plan" ([DayKind.ok]).
Future<DayKind?> pickRestReason(
  BuildContext context, {
  String title = 'What’s going on?',
  bool keep = false,
}) => showAscentActionMenu<DayKind>(
  context: context,
  title: title,
  actions: [
    for (final k in DayKind.values)
      if (k.isRest) AscentAction(k, k.label, restIcon(k), group: 'Take it off'),
    if (keep)
      const AscentAction(
        DayKind.ok,
        'I’m on it, keep my plan',
        AppIcons.playArrow,
        group: 'Or carry on',
      ),
  ],
);

/// The person's first name is read here so every place wishes them the same.
String _name(ProviderContainer c) =>
    c.read(userProfileStreamProvider).value?.name ?? '';

/// Marks today a rest day, with Undo.
Future<DayStateRow> takeDayOff(
  BuildContext context,
  DayKind kind, {
  bool tell = true,
}) async {
  final c = ProviderScope.containerOf(context, listen: false);
  final days = c.read(dayStatesProvider);
  AscentHaptics.lightImpact();
  final row = await days.takeOff(kind);
  c.invalidate(buddyPulseProvider);
  if (tell && context.mounted) {
    AscentSnackBar.undo(
      context,
      message:
          '${restTitle(kind, _name(c))}. '
          '${restDetail(kind, row.movedTasks.length)}',
      onUndo: () async {
        await days.remove(row);
        c.invalidate(buddyPulseProvider);
      },
    );
  }
  return row;
}

/// Fits what went by back in from now ([better] first brings a rest day's
/// things back), with Undo.
Future<void> replanDay(BuildContext context, {bool better = false}) async {
  final c = ProviderScope.containerOf(context, listen: false);
  final days = c.read(dayStatesProvider);
  final plan = better ? await days.feelBetter() : await days.replan();
  c.invalidate(buddyPulseProvider);
  if (!context.mounted) return;
  AscentSnackBar.undo(
    context,
    message: plan.note,
    onUndo: () async {
      await plan.undo();
      c.invalidate(buddyPulseProvider);
    },
  );
}

/// "Not today": asks why, then clears the day or keeps the plan going.
Future<void> askAboutDay(BuildContext context) async {
  final c = ProviderScope.containerOf(context, listen: false);
  final kind = await pickRestReason(context, keep: true);
  if (kind == null || !context.mounted) return;
  if (kind.isRest) {
    await takeDayOff(context, kind);
  } else {
    await c.read(dayStatesProvider).answer();
  }
}
