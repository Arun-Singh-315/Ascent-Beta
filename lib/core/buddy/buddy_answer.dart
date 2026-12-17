import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../services/quick_capture_service.dart';
import 'buddy_invite.dart';
import 'buddy_pulse.dart';

/// "What's next?", "how much water today", "any medicine?": a question, not
/// something to add.
bool isBuddyQuestion(String said) {
  final s = said.trim().toLowerCase();
  if (s.isEmpty) return false;
  if (s.endsWith('?')) return true;
  return RegExp(
    r"^(what|what's|whats|how|how's|hows|when|where|why|who|which|should|can|could|do|does|did|is|am|are|any|tell me|show (me|my))\b",
  ).hasMatch(s);
}

/// Buddy's short answer about the day, worked out on the phone.
@immutable
class BuddyAnswer {
  const BuddyAnswer(this.text, {this.detail, this.route});
  final String text;
  final String? detail;

  /// Where "Open" goes ('/things', '/hydration', '/medicine'), when anywhere.
  final String? route;
}

String _time(DateTime t) => DateFormat('h:mm a').format(t).toLowerCase();
String _l(int ml) => ml < 1000
    ? '$ml ml'
    : '${(ml / 1000).toStringAsFixed(ml % 1000 == 0 ? 0 : 1)} L';
String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// Answers questions about today from [p]: what's next, what's left, what
/// slipped, water, medicine and free time. Null when it's not one of those
/// (Buddy then takes the question).
BuddyAnswer? buddyAnswer(BuddyPulse p, String question) {
  final q = question.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(q);

  if (has(r'\b(water|drink|drank|hydrat)')) {
    final left = p.waterGoal - p.waterMl;
    return BuddyAnswer(
      p.waterMl == 0
          ? 'No water logged yet today'
          : '${_l(p.waterMl)} of ${_l(p.waterGoal)} so far',
      detail: left <= 0 ? 'Goal reached. Nice.' : '${_l(left)} to go',
      route: '/hydration',
    );
  }
  if (has(r'\b(medicine|meds|pill|pills|dose|doses|tablet|tablets)\b')) {
    final waiting = p.dosesWaiting;
    if (waiting.isNotEmpty) {
      return BuddyAnswer(
        '${_n(waiting.length, 'dose is', 'doses are')} waiting',
        detail: waiting.map((d) => '${d.name} · ${_time(d.at)}').join(', '),
        route: '/medicine',
      );
    }
    final next = [
      for (final d in p.doses)
        if (!d.taken && !d.at.isBefore(p.now)) d,
    ]..sort((a, b) => a.at.compareTo(b.at));
    return BuddyAnswer(
      next.isEmpty
          ? 'No doses waiting'
          : 'Next dose: ${next.first.name} at ${_time(next.first.at)}',
      detail: p.doses.isEmpty
          ? null
          : '${p.doses.where((d) => d.taken).length} of ${p.doses.length} taken today',
      route: '/medicine',
    );
  }
  if (has(r'\b(missed|slipped|late|overdue|behind)\b')) {
    final slipped = [...p.slipped, ...p.late];
    return BuddyAnswer(
      slipped.isEmpty
          ? 'Nothing slipped. You’re on track'
          : '${_n(slipped.length, 'thing', 'things')} slipped by',
      detail: slipped.isEmpty
          ? null
          : slipped.take(3).map((t) => t.title).join(', '),
      route: '/things',
    );
  }
  if (has(r'\b(free|busy|time do i have|spare)\b')) {
    final free = buddyFreeMinutes(p);
    return BuddyAnswer(
      free < 15 ? 'Your day is full' : '${freeLabel(free)} free before 10 pm',
      detail: p.nextUp == null
          ? null
          : 'Next: ${p.nextUp!.title} at ${_time(p.nextUp!.at!)}',
      route: '/things',
    );
  }
  if (has(r'\b(next|now|first|should i do|do i do|start)\b')) {
    final slipped = p.slipped;
    final next = p.nextUp;
    final anyTime = [
      for (final t in p.today)
        if (!t.done && t.at == null) t,
    ];
    if (slipped.isNotEmpty) {
      return BuddyAnswer(
        'Start with ${slipped.first.title}',
        detail: 'It was due at ${_time(slipped.first.at!)}',
        route: '/things',
      );
    }
    if (next != null) {
      final mins = next.at!.difference(p.now).inMinutes;
      return BuddyAnswer(
        'Next: ${next.title} at ${_time(next.at!)}',
        detail: mins <= 0
            ? 'Starting now'
            : mins < 60
            ? 'In $mins min'
            : 'In ${freeLabel(mins)}',
        route: '/things',
      );
    }
    if (anyTime.isNotEmpty) {
      return BuddyAnswer(
        'Try ${anyTime.first.title}',
        detail: 'No set time, so now works',
        route: '/things',
      );
    }
    return const BuddyAnswer(
      'Nothing waiting',
      detail: 'A good moment to plan something',
    );
  }
  if (has(
    r'\b(left|today|day|plan|pending|remaining|todo|to-do|to do|going|doing|tasks?|things)\b',
  )) {
    if (p.today.isEmpty) {
      return const BuddyAnswer(
        'Nothing on today yet',
        detail: 'Say “plan my day” and I’ll help',
      );
    }
    final next = p.nextUp;
    return BuddyAnswer(
      p.open == 0
          ? 'All ${_n(p.done, 'thing', 'things')} done today'
          : '${p.open} left · ${p.done} done',
      detail: next == null ? null : 'Next: ${next.title} at ${_time(next.at!)}',
      route: '/things',
    );
  }
  return null;
}

/// What sending [d] will do, shown under the field as you type:
/// "To-do · today 6:00 pm · Things".
String draftPreview(CaptureDraft d, DateTime now) {
  final parts = <String>[captureLabel(d.kind)];
  final at = d.at;
  if (at != null) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final gap = day.difference(today).inDays;
    final when = gap == 0
        ? 'today'
        : gap == 1
        ? 'tomorrow'
        : DateFormat('EEE d MMM').format(at);
    parts.add('$when ${_time(at)}');
  } else if (d.day != null) {
    final gap = d.day!.difference(DateTime(now.year, now.month, now.day));
    parts.add(gap.inDays == 1 ? 'tomorrow' : 'today');
  }
  if (d.amount != null) {
    final a = d.amount!;
    parts.add(a == a.roundToDouble() ? a.toStringAsFixed(0) : '$a');
  }
  parts.add(captureDestination(d.kind));
  return parts.join(' · ');
}
