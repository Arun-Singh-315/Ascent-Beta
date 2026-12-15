enum ReminderIntent { payment, medicine, communication, studyOrTask }

/// What reminder notifications say: the thing, one line of fact, and its
/// area. Picked by what the title is about (payment, medicine, people, or
/// a task).
class BoostNotificationCopy {

  static ReminderIntent detectIntent(String title) {
    final lower = title.toLowerCase();

    // Helper to check word boundaries or phrases
    bool matchesAny(List<String> keywords) {
      for (final kw in keywords) {
        if (kw.contains(' ')) {
          if (lower.contains(kw)) return true;
        } else {
          final regex = RegExp(
            r'\b' + RegExp.escape(kw) + r'\b',
            caseSensitive: false,
          );
          if (regex.hasMatch(lower)) return true;
        }
      }
      return false;
    }

    // 1. Payment & Finance intent
    final paymentWords = [
      'sip',
      'hdfc',
      'emi',
      'pay',
      'payment',
      'bill',
      'rent',
      'recharge',
      'fee',
      'fees',
      'due',
      'card',
      'transfer',
      'credit',
      'debit',
      'investment',
      'mutual fund',
      'tax',
      'premium',
      'invoice',
      'electricity',
      'broadband',
      'water bill',
    ];
    if (matchesAny(paymentWords)) return ReminderIntent.payment;

    // 2. Health & Medicine intent
    final medicineWords = [
      'medicine',
      'pill',
      'pills',
      'tablet',
      'tablets',
      'capsule',
      'capsules',
      'syrup',
      'drops',
      'dose',
      'vitamin',
      'vitamins',
      'bp',
      'thyroid',
      'insulin',
      'ointment',
      'injection',
      'medication',
      'doctor',
      'clinic',
      'hospital',
    ];
    if (matchesAny(medicineWords)) return ReminderIntent.medicine;

    // 3. Communication / Meetings
    final commWords = [
      'call',
      'ring',
      'reach out',
      'meet',
      'meeting',
      'zoom',
      'talk to',
      'appointment',
      'connect with',
    ];
    if (matchesAny(commWords)) return ReminderIntent.communication;

    return ReminderIntent.studyOrTask;
  }

  /// The alert at the scheduled time. Short facts, no emoji and no pep
  /// talk (Arun's call, 15 Dec 2026): the title is the thing itself, the
  /// body one line saying what it is now, the summary its area.
  static NotificationMessage forScheduledTask(String taskTitle) =>
      switch (detectIntent(taskTitle)) {
        ReminderIntent.payment => NotificationMessage(
          title: taskTitle,
          body: 'Payment due now',
          summary: 'Money',
        ),
        ReminderIntent.medicine => NotificationMessage(
          title: taskTitle,
          body: 'Take now',
          summary: 'Care',
        ),
        ReminderIntent.communication => NotificationMessage(
          title: taskTitle,
          body: 'Now · Call or message',
          summary: 'People',
        ),
        ReminderIntent.studyOrTask => NotificationMessage(
          title: taskTitle,
          body: 'Now · Start with 5 min',
          summary: 'Things',
        ),
      };

  /// The one follow-up, 20 minutes later, when it still isn't done.
  static NotificationMessage forMissingYouFollowUp(String taskTitle) =>
      switch (detectIntent(taskTitle)) {
        ReminderIntent.payment => NotificationMessage(
          title: 'Still due: $taskTitle',
          body: 'Payment pending',
          summary: 'Money',
        ),
        ReminderIntent.medicine => NotificationMessage(
          title: 'Still not taken: $taskTitle',
          body: 'Medicine pending',
          summary: 'Care',
        ),
        ReminderIntent.communication => NotificationMessage(
          title: 'Still to do: $taskTitle',
          body: 'Call or message pending',
          summary: 'People',
        ),
        ReminderIntent.studyOrTask => NotificationMessage(
          title: 'Still waiting: $taskTitle',
          body: 'Start with 5 min',
          summary: 'Things',
        ),
      };

  /// Mid-day check (14:30).
  static NotificationMessage forMiddayCheck() => const NotificationMessage(
    title: 'Halfway through today',
    body: 'Pick one thing · 10 min',
    summary: 'Today',
  );

  /// Evening streak check (20:30).
  static NotificationMessage forEveningStreakGuardian() =>
      const NotificationMessage(
        title: 'Before the day ends',
        body: 'One thing keeps your streak',
        summary: 'Today',
      );

  /// The test notification from Settings.
  static NotificationMessage forTestBoost() => const NotificationMessage(
    title: 'Notifications are on',
    body: 'This is how Ascent reminds you',
    summary: 'Ascent',
  );
}

class NotificationMessage {
  final String title;
  final String body;
  final String summary;

  const NotificationMessage({
    required this.title,
    required this.body,
    required this.summary,
  });
}
