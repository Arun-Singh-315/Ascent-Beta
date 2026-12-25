import 'package:flutter/foundation.dart';

import '../travel/booking_service.dart';
import '../travel/travel_service.dart';
import 'buddy_pulse.dart';
import 'plan_record.dart';

/// A single AI-style contextual prompt chip shown on Home's Riya card.
@immutable
class RiyaPrompt {
  const RiyaPrompt({
    required this.label,
    required this.prompt,
    this.route,
  });

  final String label;

  /// Sent to Riya / Plan Pad when [route] is null.
  final String prompt;

  /// Direct screen route when the prompt is an immediate action (e.g. bookings).
  final String? route;
}

/// Higher-order contextual intelligence brief for Home's assistant card.
/// Deliberately excludes raw pill/water counters and dumb "11h free" tickers
/// so Riya feels like an intelligent partner, not a duplicate dashboard.
@immutable
class RiyaBrief {
  const RiyaBrief({
    required this.headline,
    required this.prompts,
    this.isAiConnected = false,
  });

  final String headline;
  final List<RiyaPrompt> prompts;
  final bool isAiConnected;
}

/// Pure ranker synthesizing cross-domain context into one smart brief and
/// up to 3 relevant contextual actions. Works 100% offline.
RiyaBrief buildRiyaBrief({
  required DateTime now,
  required bool hasClaudeKey,
  required bool resting,
  required bool hasDraft,
  required int slippedCount,
  BuddyPulse? pulse,
  PlanRecord? record,
  TripView? upcomingTrip,
  String? tripPendingLine,
  int pendingBookingCount = 0,
  List<BookingView>? bookings,
  int suspiciousMoneyCount = 0,
}) {
  final hour = now.hour;
  final prompts = <RiyaPrompt>[];
  String headline;

  if (resting) {
    headline = 'Taking it easy today. I’ve paused the rush — let me know when you want to plan tomorrow.';
    prompts.add(const RiyaPrompt(label: 'Plan tomorrow', prompt: 'Plan tomorrow'));
  } else if (hasDraft) {
    headline = 'You have a draft plan waiting. Pick up where you left off and I’ll fit the times cleanly.';
    prompts.add(const RiyaPrompt(label: 'Continue plan', prompt: 'Plan my day'));
  } else if (pulse != null && pulse.followUps.isNotEmpty) {
    final f = pulse.followUps.first;
    headline = 'Quick check-in: you wanted to “${f.what}”. Should I mark it done or find a new slot?';
  } else if (suspiciousMoneyCount > 0) {
    headline =
        '${suspiciousMoneyCount == 1 ? 'One payment' : '$suspiciousMoneyCount payments'} in Money needs your confirmation. I can help you review your week too.';
    prompts.add(
      const RiyaPrompt(
        label: 'Review Money alerts',
        prompt: 'Check money',
        route: '/money',
      ),
    );
  } else if (upcomingTrip != null &&
      tripPendingLine != null &&
      pendingBookingCount > 0) {
    final start = upcomingTrip.trip.startDay;
    final daysLeft = start == null
        ? null
        : DateTime(start.year, start.month, start.day)
            .difference(DateTime(now.year, now.month, now.day))
            .inDays;
    final when = daysLeft == null
        ? 'coming up'
        : daysLeft <= 0
        ? 'starting today'
        : daysLeft == 1
        ? 'tomorrow'
        : 'in $daysLeft days';
    headline =
        'Your ${upcomingTrip.trip.name} trip is $when — $tripPendingLine. Want to wrap that up first?';
    prompts.add(
      RiyaPrompt(
        label: 'Finish ${upcomingTrip.trip.name} bookings',
        prompt: 'Help with ${upcomingTrip.trip.name} trip',
        route: '/travel/v2/bookings?trip=${upcomingTrip.id}',
      ),
    );
  } else if (slippedCount >= 2) {
    headline =
        'A few tasks slipped past their slot today. I can reshape what’s left around your remaining hours.';
    prompts.add(const RiyaPrompt(label: 'Replan my day', prompt: 'Plan my day'));
  } else if (record != null && record.lines.isNotEmpty) {
    headline = record.lines.first;
  } else if (hour >= 5 && hour < 12) {
    headline = 'Fresh morning ahead. Tell me your top priority and I’ll draft a balanced schedule around it.';
  } else if (hour >= 12 && hour < 17) {
    headline = 'Afternoon check-in. Want to tighten the rest of today or offload something to tomorrow?';
  } else if (hour >= 17 && hour < 21) {
    headline = 'Winding down soon. I can summarize what got done today and sketch a calm plan for tomorrow.';
  } else {
    headline = 'Quiet evening. Drop any loose thoughts or tomorrow’s priorities and I’ll organize them.';
  }

  // Always offer up to 3 unique, genuinely smart actions.
  void addPrompt(RiyaPrompt p) {
    if (prompts.length >= 3) return;
    if (prompts.any((x) => x.label.toLowerCase() == p.label.toLowerCase())) {
      return;
    }
    prompts.add(p);
  }

  if (hour >= 17 || hour < 5) {
    addPrompt(const RiyaPrompt(label: 'Plan tomorrow', prompt: 'Plan tomorrow'));
  } else {
    addPrompt(const RiyaPrompt(label: 'Plan my day', prompt: 'Plan my day'));
  }
  if (upcomingTrip != null && pendingBookingCount == 0) {
    addPrompt(
      RiyaPrompt(
        label: 'Review ${upcomingTrip.trip.name}',
        prompt: 'Brief me on ${upcomingTrip.trip.name}',
        route: '/travel/trip?id=${upcomingTrip.id}',
      ),
    );
  }
  addPrompt(
    const RiyaPrompt(label: 'What’s left today?', prompt: "What's left today?"),
  );
  addPrompt(
    const RiyaPrompt(label: 'Plan my evening', prompt: 'Plan my evening'),
  );

  return RiyaBrief(
    headline: headline,
    prompts: prompts,
    isAiConnected: hasClaudeKey,
  );
}
