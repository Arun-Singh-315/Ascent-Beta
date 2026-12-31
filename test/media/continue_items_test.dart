import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/media/continue_items.dart';
import 'package:ascent/core/media/media_history.dart';
import 'package:ascent/core/notifications/notification_policy.dart';
import 'package:ascent/core/notifications/nourish_alerts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 28, 12, 0);

  test(
    'buildContinueShelf merges media (48h), Library (7d), and paused Focus',
    () {
      final media = [
        MediaItem(
          title: 'Flutter Architecture Talk',
          artist: 'Flutter',
          package: 'com.google.android.youtube',
          source: 'YouTube',
          at: now.subtract(const Duration(hours: 30)), // kept under 48h!
        ),
        MediaItem(
          title: 'Very old podcast',
          package: 'com.spotify.music',
          source: 'Spotify',
          at: now.subtract(const Duration(hours: 60)), // dropped (>48h)
        ),
      ];
      final doc = LibraryItemRow(
        id: 'doc-1',
        title: 'System Design Notes',
        kind: 'pdf',
        pageCount: 20,
        page: 9,
        position: 0,
        status: 'reading',
        minutesRead: 25,
        lastOpenedAt: now.subtract(const Duration(days: 2)),
        createdAt: now.subtract(const Duration(days: 10)),
        updatedAt: now.subtract(const Duration(days: 2)),
      );
      final focus = TimeSession(
        id: 7,
        label: 'Deep work',
        activityType: 'study',
        categoryId: 1,
        startedAt: now.subtract(const Duration(minutes: 25)),
        pausedIntervals: '[]',
        status: 'paused',
        durationSeconds: 1200,
        activityRefType: 'task',
        createdAt: now,
      );

      final shelf = buildContinueShelf(
        now: now,
        media: media,
        libraryItems: [doc],
        pausedFocus: focus,
      );
      expect(shelf.map((i) => i.kind), [
        ContinueKind.focus,
        ContinueKind.media,
        ContinueKind.library,
      ]);
      expect(shelf.last.subtitle, 'PDF · 50% read');
    },
  );

  test(
    'pin keeps item first even when older; dismiss hides only that item',
    () {
      final media = [
        MediaItem(
          title: 'Old pinned video',
          package: 'com.google.android.youtube',
          source: 'YouTube',
          at: now.subtract(const Duration(days: 5)),
        ),
        MediaItem(
          title: 'New song',
          package: 'com.spotify.music',
          source: 'Spotify',
          at: now.subtract(const Duration(minutes: 10)),
        ),
        MediaItem(
          title: 'Dismissed episode',
          package: 'com.spotify.music',
          source: 'Spotify',
          at: now.subtract(const Duration(minutes: 5)),
        ),
      ];

      final shelf = buildContinueShelf(
        now: now,
        media: media,
        pinnedIds: {'media:com.google.android.youtube|old pinned video'},
        dismissedIds: {'media:com.spotify.music|dismissed episode'},
      );
      expect(shelf.map((i) => i.title), ['Old pinned video', 'New song']);
      expect(shelf.first.pinned, isTrue);
    },
  );

  test('NourishAlerts.upcomingSlots schedules active habits across 2 days', () {
    final habit = NourishHabit(
      id: 1,
      uuid: 'h1',
      title: 'Fresh juice',
      category: 'juice',
      servingNote: '1 glass',
      timeSlot: '15:00',
      fluidMl: 250,
      daysOfWeek: '1,2,3,4,5,6,7',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
    final paused = NourishHabit(
      id: 2,
      uuid: 'h2',
      title: 'Paused salad',
      category: 'greens',
      servingNote: '',
      timeSlot: '13:00',
      daysOfWeek: '1,2,3,4,5,6,7',
      isActive: false,
      createdAt: now,
      updatedAt: now,
    );
    final slots = NourishAlerts.upcomingSlots([habit, paused], now);
    expect(slots, hasLength(2));
    expect(slots.first.$2.title, 'Fresh juice');
    expect(slots.first.$1, DateTime(2026, 12, 28, 15, 0));
    expect(slots.last.$1, DateTime(2026, 12, 29, 15, 0));

    // Already logged today -> skipped today, kept tomorrow.
    final skippedToday = NourishAlerts.upcomingSlots(
      [habit],
      now,
      loggedHabitIdsToday: {1},
    );
    expect(skippedToday, hasLength(1));
    expect(skippedToday.single.$1, DateTime(2026, 12, 29, 15, 0));

    // Quiet hours block late-night habits.
    final late = habit.copyWith(id: 3, timeSlot: '23:30');
    final quietFiltered = NourishAlerts.upcomingSlots(
      [late],
      now,
      quiet: const QuietHours(on: true, from: 22 * 60 + 30, to: 7 * 60),
    );
    expect(quietFiltered, isEmpty);

    // Multiple habits within 10 min collapse into 1 grouped moment.
    final fruit = habit.copyWith(id: 4, title: 'Fruit', timeSlot: '15:05');
    final grouped = NourishAlerts.groupMoments(
      NourishAlerts.upcomingSlots([habit, fruit], now),
    );
    expect(grouped, hasLength(2)); // 1 today, 1 tomorrow (NOT 4 alerts!)
    expect(grouped.first.habits, hasLength(2));
  });
}
