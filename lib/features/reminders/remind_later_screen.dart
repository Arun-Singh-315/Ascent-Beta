import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/surface_tokens.dart';
import '../../core/notifications/medicine_actions.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/notifications/reminder_button.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/reminder_actions.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// "Later" on a notification: one small question over Home. [about] says
/// what it is for: `logIds` (doses), `reminder`, or a plan check-in's own
/// `checkin`, `at` and `occ`.
class RemindLaterScreen extends ConsumerStatefulWidget {
  const RemindLaterScreen({super.key, required this.about});
  final Map<String, String> about;

  @override
  ConsumerState<RemindLaterScreen> createState() => _RemindLaterScreenState();
}

class _RemindLaterScreenState extends ConsumerState<RemindLaterScreen> {
  bool _busy = false;

  /// Closes this first, so the answer is said on the page below.
  void _close() => context.canPop() ? context.pop() : context.go('/home');

  Future<void> _wait(Duration wait, String label) async {
    if (_busy) return;
    setState(() => _busy = true);
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final reminder = int.tryParse(widget.about['reminder'] ?? '');
    final doses = doseIdsIn(
      Uri(path: '/medicine', queryParameters: widget.about).toString(),
    );
    var done = false;
    try {
      if (doses.isNotEmpty) {
        await remindDosesLater(db, doses, wait);
        done = true;
      } else if (reminder != null) {
        done =
            await ReminderActions(
              db,
              sync: (id) => syncReminderOnDevice(db, id),
            ).snooze(reminder, DateTime.now().add(wait)) !=
            null;
      }
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    messenger?.showSnackBar(
      AscentSnackBar.build(
        context,
        content: Text(done ? 'Back in $label' : 'That one is already gone'),
      ),
    );
    _close();
  }

  /// A check-in is answered by Home, like its Done button.
  void _answer(String answer) {
    _close();
    NotificationService.onNotificationNavigate?.call(
      Uri(
        path: '/home',
        queryParameters: {...widget.about, 'answer': answer},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final checkIn = widget.about.containsKey('checkin');
    Widget button(String key, String label, VoidCallback onPressed) =>
        AscentButton.tonal(
          key: ValueKey(key),
          label: label,
          expanded: true,
          onPressed: _busy ? null : onPressed,
        );
    return AscentDialog(
      title: checkIn ? 'Not done yet?' : 'Remind me again in',
      actions: checkIn
          ? [
              button('later_30', 'Ask in 30 min', () => _answer('later')),
              const SizedBox(height: AppSpace.s8),
              button('later_skip', 'Skip it', () => _answer('skip')),
            ]
          : [
              button(
                'later_10',
                '10 min',
                () => _wait(const Duration(minutes: 10), '10 min'),
              ),
              const SizedBox(height: AppSpace.s8),
              button(
                'later_60',
                '1 hour',
                () => _wait(const Duration(hours: 1), '1 hour'),
              ),
            ],
    );
  }
}
