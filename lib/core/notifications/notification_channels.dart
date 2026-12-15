import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The four stacks notifications come in: one card each when several wait.
enum NotifyGroup {
  care('ascent.group.care', 'Care', 'ic_notify_care'),
  plan('ascent.group.plan', 'Plan', 'ic_notify_plan'),
  money('ascent.group.money', 'Money', 'ic_notify_money'),
  brief('ascent.group.brief', 'Ascent', 'ic_notify_brief');

  const NotifyGroup(this.key, this.label, this.glyph);
  final String key, label;

  /// The rounded picture beside the text (a drawable).
  final String glyph;
}

/// Every channel Ascent posts to (Arun's V2 spec, 15 Dec 2026). Android fixes
/// loudness per channel, not per notification, so Care and Plan each have a
/// second, softer channel: a glass of water must not ring like a medicine.
enum NotifyChannel {
  care(
    'ascent_care_v2',
    'Medicine',
    'Doses, when they are due',
    Importance.high,
    NotifyGroup.care,
  ),
  water(
    'ascent_water_v2',
    'Water',
    'A glass now and then, until your goal',
    Importance.defaultImportance,
    NotifyGroup.care,
  ),
  plan(
    'ascent_plan_v2',
    'Reminders',
    'Reminders you set',
    Importance.high,
    NotifyGroup.plan,
  ),
  steps(
    'ascent_steps_v2',
    'Plan steps and check-ins',
    'What is next in your plan, promises and follow-ups',
    Importance.defaultImportance,
    NotifyGroup.plan,
  ),
  money(
    'ascent_money_v2',
    'Money',
    'Bills, renewals and failed payments',
    Importance.high,
    NotifyGroup.money,
  ),
  brief(
    'ascent_brief_v2',
    'Morning brief and quiet hours',
    'Silent: the day at a glance, and anything due in quiet hours',
    Importance.low,
    NotifyGroup.brief,
  );

  const NotifyChannel(
    this.id,
    this.label,
    this.about,
    this.importance,
    this.group,
  );
  final String id, label, about;
  final Importance importance;
  final NotifyGroup group;

  bool get silent => importance == Importance.low;

  AndroidNotificationChannel get android => AndroidNotificationChannel(
    id,
    label,
    description: about,
    groupId: group.key,
    importance: importance,
    playSound: !silent,
    enableVibration: !silent,
  );
}

/// Channels older versions made; removed from the phone's settings.
const retiredNotifyChannels = [
  'ascent_boost_nudges',
  'ascent_study_reminders',
  'ascent_catch_up',
  'ascent_timer_alerts',
  'ascent_medicine_reminders',
  'ascent_hydration_reminders',
  'ascent_quiet_reminders_v2',
  'ascent_promises_v1',
  'ascent_things_check_ins_v1',
  'ascent_things_wrapup_v1',
  'ascent_buddy_v1',
  'ascent_plan_v1',
  'ascent_momentum_wake',
  'ascent_momentum_commitments',
  'ascent_momentum_winddown',
];
