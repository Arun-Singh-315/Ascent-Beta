import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/notifications/day_brief.dart';
import '../../../core/notifications/notification_copy.dart';
import '../../../core/notifications/water_alerts.dart';
import '../../../shared/widgets/ascent_card.dart';

/// Every kind of notification as it reads on the phone, with made-up
/// content: the words come from [notificationCopyFor] itself.
class NotificationSamples extends StatelessWidget {
  const NotificationSamples({super.key});

  static List<NotificationCopy> get copies {
    final day = DateTime(2026, 12, 15);
    DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 15, h, m);
    NotificationCopy one(NotifyKind kind, NotifyItem item) =>
        notificationCopyFor(kind, [item]);
    return [
      notificationCopyFor(NotifyKind.dose, [
        NotifyItem('Vitamin D3', detail: '1 tablet', at: at(8)),
        NotifyItem('Iron', detail: '1 tablet', at: at(8)),
        NotifyItem('Zinc', detail: '1 capsule', at: at(8)),
      ]),
      one(
        NotifyKind.doseAgain,
        NotifyItem('Iron', note: 'After food', at: at(8)),
      ),
      waterCopy(1300, 2500),
      one(NotifyKind.reminder, NotifyItem('Call mom', at: at(18))),
      one(NotifyKind.checkIn, NotifyItem('Gym', at: at(19))),
      one(
        NotifyKind.planStep,
        const NotifyItem(
          'DSA practice',
          detail: 'in 10 min',
          note: '45 min · then Reading at 8:00 pm',
        ),
      ),
      one(
        NotifyKind.recap,
        const NotifyItem(
          'Evening plan',
          detail: '2 of 3 done',
          note: 'Open: Reading',
        ),
      ),
      one(NotifyKind.dayCheck, const NotifyItem('“Gym” and 2 more went by.')),
      one(NotifyKind.followUp, NotifyItem('Call the bank', at: at(17))),
      one(
        NotifyKind.promise,
        const NotifyItem('No sugar', note: 'Did you stay clean today?'),
      ),
      morningBrief(day, now: day, doses: {at(8), at(20)})!.copy,
      notificationCopyFor(NotifyKind.wrap, const [
        NotifyItem('Reading'),
        NotifyItem('Book dentist'),
      ]),
      one(NotifyKind.changed, const NotifyItem('DSA moved to 8:30 pm')),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      key: const ValueKey('lab_notifications'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in copies)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s8),
            child: AscentCard(
              padding: const EdgeInsets.all(AppSpace.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.summary,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                  Text(
                    c.title,
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                  for (final l in c.lines)
                    Text(
                      l,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
