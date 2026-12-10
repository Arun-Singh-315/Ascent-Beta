import '../../../core/providers/database_provider.dart';
import 'home_day.dart';

/// The evening wrap-up's numbers. Pure, so it can be unit tested.
class EveningWrap {
  const EveningWrap({
    required this.done,
    required this.open,
    required this.movableTaskIds,
    required this.waterMl,
  });

  factory EveningWrap.from(TodayList list, {required int waterMl}) =>
      EveningWrap(
        done: list.done,
        open: list.pending.length,
        movableTaskIds: [
          for (final a in list.pending)
            if (a.linkedTaskId != null &&
                !a.isDailyStanding &&
                a.status != TodayActivityStatus.done)
              a.linkedTaskId!,
        ],
        waterMl: waterMl,
      );

  final int done, open, waterMl;

  /// To-dos that "Move to tomorrow" can carry over (not medicine, not
  /// standing daily items).
  final List<int> movableTaskIds;

  /// "4 done · 2 still open · 1.6 L water", leaving out what is zero.
  String get line {
    final parts = [
      if (done > 0) '$done done',
      if (open > 0) '$open still open',
      if (waterMl > 0) '${(waterMl / 1000).toStringAsFixed(1)} L water',
    ];
    return parts.isEmpty ? 'A quiet day' : parts.join(' · ');
  }

  /// One kind sentence about the day, never shaming what is left.
  String get message {
    if (open == 0 && done > 0) return 'Everything’s done. Rest well.';
    if (open > 0 && movableTaskIds.isNotEmpty) {
      return 'Carry what’s left to tomorrow, or let it wait.';
    }
    if (open > 0) return 'Some things are still open. That’s okay.';
    return 'Set up tomorrow so the morning starts easy.';
  }
}

/// The wrap-up shows from 9 pm until midnight.
bool isWrapUpTime(DateTime now) => now.hour >= 21;
