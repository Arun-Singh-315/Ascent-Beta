import 'dart:async';

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/nourish/nourish_models.dart';
import '../database/app_database.dart';
import 'notification_channels.dart';
import 'notification_copy.dart';
import 'notification_policy.dart';
import 'notification_service.dart';

/// Grouped reminder moment for **Ascent Nourish** habits scheduled within
/// [notifyMoment] (10 min) of each other — 3 habits at 11:00 produce **1**
/// calm notification, never 3 buzzing alerts.
class NourishMoment {
  const NourishMoment(this.at, this.habits);
  final DateTime at;
  final List<NourishHabit> habits;
}

/// Schedules gentle, budgeted local reminders for active **Ascent Nourish**
/// habits (next 48 hours, opening `/nourish`):
/// - Grouped via [byMoment] (10-minute window)
/// - Respects [QuietHours] (never wakes you during sleep hours)
/// - Shares Ascent's central [NotifyBudget] (`perDay = 8` hard cap)
/// - Skips habits already logged/skipped today
/// - Debounced (600 ms) + single-flight so rapid taps trigger **1** sync
/// - Tracks actual slot count so cold start cancels only previously set IDs
class NourishAlerts {
  const NourishAlerts(this.db, {NotificationService? service})
    : _service = service;

  final AppDatabase db;
  final NotificationService? _service;

  static const baseId = 860000;
  static const maxSlots = 12;
  static const _source = 'nourish';
  static const _lastCountKey = 'nourish_alerts_count_v1';

  static Timer? _debounce;
  static bool _syncing = false;
  static bool _queued = false;

  /// Pure slot computation for the next 2 days (kept simple for unit tests).
  static List<(DateTime at, NourishHabit habit)> upcomingSlots(
    List<NourishHabit> habits,
    DateTime now, {
    Set<int> loggedHabitIdsToday = const {},
    QuietHours? quiet,
  }) {
    final out = <(DateTime, NourishHabit)>[];
    final today = DateTime(now.year, now.month, now.day);
    for (var dayOffset = 0; dayOffset < 2; dayOffset++) {
      final day = today.add(Duration(days: dayOffset));
      for (final h in habits) {
        if (!h.isActive || !isHabitScheduledOn(h, day.weekday)) continue;
        if (dayOffset == 0 && loggedHabitIdsToday.contains(h.id)) continue;
        final parts = h.timeSlot.split(':');
        final hh = int.tryParse(parts.first) ?? 11;
        final mm = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
        final at = DateTime(day.year, day.month, day.day, hh, mm);
        if (!at.isAfter(now.add(const Duration(seconds: 30)))) continue;
        if (quiet != null && quiet.covers(at)) continue;
        out.add((at, h));
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  /// Collapses simultaneous habit slots into 1 calm moment per 10-min window.
  static List<NourishMoment> groupMoments(
    List<(DateTime at, NourishHabit habit)> slots,
  ) {
    final grouped = byMoment(slots, (s) => s.$1, window: notifyMoment);
    return [
      for (final g in grouped)
        NourishMoment(g.first.$1, [for (final s in g) s.$2]),
    ];
  }

  /// Syncs scheduled Nourish reminders safely (never throws in tests).
  Future<void> sync() async {
    if (_syncing) {
      _queued = true;
      return;
    }
    _syncing = true;
    final svc = _service ?? NotificationService.instance;
    try {
      await svc.batch(() async {
        final now = DateTime.now();
        final prefs = await SharedPreferences.getInstance();
        final quiet = QuietHours.read(prefs);
        final prevCount = (prefs.getInt(_lastCountKey) ?? maxSlots).clamp(
          0,
          maxSlots,
        );
        for (var i = 0; i < prevCount; i++) {
          await svc.cancel(baseId + i);
        }

        final dao = NourishDao(db);
        final habits = await dao.watchHabits().first;
        final todayStr = DateFormat('yyyy-MM-dd').format(now);
        final todayLogs = await dao.watchLogsForDate(todayStr).first;
        final loggedIds = {
          for (final l in todayLogs)
            if (l.habitId != null) l.habitId!,
        };

        final rawSlots = upcomingSlots(
          habits,
          now,
          loggedHabitIdsToday: loggedIds,
          quiet: quiet,
        );
        final moments = groupMoments(rawSlots);

        final budget = await NotifyBudget.open(now);
        final fitted = budget
            .fit<NourishMoment>(_source, moments, (m) => m.at)
            .take(maxSlots)
            .toList();
        await budget.plan(_source, [for (final m in fitted) m.at]);
        await prefs.setInt(_lastCountKey, fitted.length);

        for (final (i, m) in fitted.indexed) {
          final first = m.habits.first;
          final title = m.habits.length == 1
              ? first.title
              : '${first.title} & ${m.habits.length - 1} more';
          final lines = <String>[
            if (m.habits.length == 1 && first.servingNote.trim().isNotEmpty)
              first.servingNote.trim()
            else if (m.habits.length > 1)
              m.habits.skip(1).take(3).map((h) => h.title).join(' · '),
            if (m.habits.length == 1 && first.fluidMl != null)
              '+${first.fluidMl} ml counted toward Water',
          ];
          await svc.scheduleNotice(
            id: baseId + i,
            at: m.at,
            copy: NotificationCopy(
              title,
              lines.isEmpty ? ['Tap to log in Ascent Nourish'] : lines,
              'Nourish',
            ),
            channel: NotifyChannel.water,
            payload: '/nourish',
            exact: false,
          );
        }
      });
    } catch (_) {
      // No-op when notification plugin isn't registered (e.g. widget tests).
    } finally {
      _syncing = false;
      if (_queued) {
        _queued = false;
        syncSoon(db);
      }
    }
  }

  /// Debounced fire-and-forget helper so rapid edits/taps run **1** sync.
  static void syncSoon(AppDatabase db) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      unawaited(NourishAlerts(db).sync());
    });
  }
}
