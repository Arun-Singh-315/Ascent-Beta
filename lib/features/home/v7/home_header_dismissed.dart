import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/settings_provider.dart';

/// Persisted set of Home header notification IDs the user has already
/// entertained (tapped, swiped away, acted on, or cleared).
///
/// Unlike the older per-day key that wiped at midnight and resurrected stale
/// transactions / bills every morning, entertained IDs stay dismissed across
/// app restarts and days (bounded LRU of the most recent [maxStoredIds] IDs).
/// Genuinely new occurrences carry fresh IDs and still appear live.
class HeaderFeedDismissedNotifier extends Notifier<Set<String>> {
  static const prefsKey = 'home_header_dismissed_v2';
  static const maxStoredIds = 400;

  @override
  Set<String> build() {
    try {
      final prefs = ref.watch(sharedPreferencesProvider);
      final saved = prefs.getStringList(prefsKey);
      if (saved != null && saved.isNotEmpty) {
        return saved.toSet();
      }
    } catch (_) {}
    return const <String>{};
  }

  void _save(Set<String> next) {
    final list = next.toList(growable: false);
    final trimmed = list.length > maxStoredIds
        ? list.sublist(list.length - maxStoredIds)
        : list;
    state = trimmed.toSet();
    try {
      ref.read(sharedPreferencesProvider).setStringList(prefsKey, trimmed);
    } catch (_) {}
  }

  void dismissAll(Iterable<String> ids) {
    final additions = ids.where((id) => id.isNotEmpty);
    if (additions.isEmpty) return;
    final next = {...state, ...additions};
    if (next.length == state.length) return;
    _save(next);
  }

  void undismissAll(Iterable<String> ids) {
    final removals = ids.where((id) => id.isNotEmpty).toSet();
    if (removals.isEmpty) return;
    final next = {...state}..removeAll(removals);
    if (next.length == state.length) return;
    _save(next);
  }

  void restoreAll() {
    if (state.isEmpty) return;
    state = const <String>{};
    try {
      ref.read(sharedPreferencesProvider).remove(prefsKey);
    } catch (_) {}
  }
}

final headerFeedDismissedProvider =
    NotifierProvider<HeaderFeedDismissedNotifier, Set<String>>(
      HeaderFeedDismissedNotifier.new,
    );
