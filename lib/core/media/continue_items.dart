import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/settings_provider.dart';
import 'media_history.dart';

enum ContinueKind { media, library, focus }

/// Unified item for Home's single **“Back to it”** shelf — combines external
/// media (YouTube, Spotify, podcasts, VLC, Chrome video, etc.) with your own
/// Ascent work (paused Focus sessions, recently opened Library PDFs/notes).
@immutable
class ContinueItem {
  const ContinueItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.at,
    this.route,
    this.media,
    this.progress,
    this.pinned = false,
  });

  final String id;
  final ContinueKind kind;
  final String title;
  final String subtitle;
  final String badge;
  final DateTime at;

  /// In-app route to open (for Library / Focus items).
  final String? route;

  /// Underlying Android media item (for external media resume).
  final MediaItem? media;

  /// Optional 0..1 completion ratio (Library docs / PDFs).
  final double? progress;

  final bool pinned;
}

const continuePinnedKey = 'ascent_continue_pinned_v1';
const continueDismissedKey = 'ascent_continue_dismissed_v1';

/// Pure builder for Home's unified **“Back to it”** shelf:
/// - Pinned items stay first regardless of age
/// - Paused Focus session (immediate)
/// - Last opened Library item within 7 days (with progress `%`)
/// - Recent external media within 48 hours (each title once)
/// - Per-item dismissed IDs are cleanly filtered out (no wiping all history!)
List<ContinueItem> buildContinueShelf({
  required DateTime now,
  List<MediaItem> media = const [],
  List<LibraryItemRow> libraryItems = const [],
  TimeSession? pausedFocus,
  Set<String> pinnedIds = const {},
  Set<String> dismissedIds = const {},
  Duration mediaWindow = const Duration(hours: 48),
  Duration libraryWindow = const Duration(days: 7),
  int maxMedia = 5,
  int maxLibrary = 2,
}) {
  final all = <ContinueItem>[];

  // 1. Paused Focus session.
  if (pausedFocus != null) {
    final id = 'focus:${pausedFocus.id}';
    if (!dismissedIds.contains(id) || pinnedIds.contains(id)) {
      all.add(
        ContinueItem(
          id: id,
          kind: ContinueKind.focus,
          title: pausedFocus.label.trim().isEmpty
              ? 'Focus session'
              : pausedFocus.label.trim(),
          subtitle: 'Paused · tap to resume',
          badge: 'Focus',
          at: pausedFocus.startedAt,
          route: '/focus',
          pinned: pinnedIds.contains(id),
        ),
      );
    }
  }

  // 2. Recently opened unfinished Library items (PDF / DOCX / Note / TXT).
  final recentDocs = libraryItems.where((doc) {
    if (doc.lastOpenedAt == null || doc.status == 'done') return false;
    final age = now.difference(doc.lastOpenedAt!);
    return age <= libraryWindow || pinnedIds.contains('library:${doc.id}');
  }).toList()..sort((a, b) => b.lastOpenedAt!.compareTo(a.lastOpenedAt!));
  for (final doc in recentDocs.take(maxLibrary)) {
    final id = 'library:${doc.id}';
    if (dismissedIds.contains(id) && !pinnedIds.contains(id)) continue;
    final double? pct =
        (doc.kind == 'pdf' && (doc.pageCount ?? 0) > 0 && doc.page != null)
        ? ((doc.page! + 1) / doc.pageCount!).clamp(0.0, 1.0)
        : (doc.position > 0 ? doc.position.clamp(0.0, 1.0) : null);
    final pctText = pct == null ? null : '${(pct * 100).round()}% read';
    final sub = [
      doc.kind.toUpperCase(),
      ?pctText,
      if (doc.shelf?.trim().isNotEmpty == true) doc.shelf!.trim(),
    ].join(' · ');
    all.add(
      ContinueItem(
        id: id,
        kind: ContinueKind.library,
        title: doc.title,
        subtitle: sub,
        badge: 'Library',
        at: doc.lastOpenedAt!,
        route: '/library',
        progress: pct,
        pinned: pinnedIds.contains(id),
      ),
    );
  }

  // 3. External media notifications (YouTube, Spotify, Podcasts, Chrome, etc.)
  // Uses generous 48h window so yesterday evening's video/podcast stays handy.
  final seen = <String>{};
  var mediaAdded = 0;
  for (final m in media) {
    final id = 'media:${m.package}|${m.title.toLowerCase()}';
    if (!seen.add(id)) continue;
    final isPinned = pinnedIds.contains(id);
    if (!isPinned && now.difference(m.at) > mediaWindow) continue;
    if (dismissedIds.contains(id) && !isPinned) continue;
    if (!isPinned && mediaAdded >= maxMedia) continue;
    if (!isPinned) mediaAdded++;
    final sub = [
      if (m.artist.trim().isNotEmpty) m.artist.trim(),
      if (m.source.trim().isNotEmpty) m.source.trim(),
    ].join(' · ');
    all.add(
      ContinueItem(
        id: id,
        kind: ContinueKind.media,
        title: m.title,
        subtitle: sub.isEmpty ? 'Media' : sub,
        badge: m.source.trim().isEmpty ? 'Media' : m.source.trim(),
        at: m.at,
        media: m,
        pinned: isPinned,
      ),
    );
  }

  // Pinned items always float first; then newest first.
  all.sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    return b.at.compareTo(a.at);
  });
  return all;
}

class ContinuePrefsNotifier
    extends Notifier<({Set<String> pinned, Set<String> dismissed})> {
  @override
  ({Set<String> pinned, Set<String> dismissed}) build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return (
      pinned: (prefs.getStringList(continuePinnedKey) ?? const []).toSet(),
      dismissed: (prefs.getStringList(continueDismissedKey) ?? const [])
          .toSet(),
    );
  }

  Future<void> togglePin(String id) async {
    final nextPinned = {...state.pinned};
    final nextDismissed = {...state.dismissed}..remove(id);
    if (!nextPinned.remove(id)) {
      nextPinned.add(id);
    }
    state = (pinned: nextPinned, dismissed: nextDismissed);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setStringList(continuePinnedKey, nextPinned.toList());
    await prefs.setStringList(continueDismissedKey, nextDismissed.toList());
  }

  Future<void> dismiss(String id) async {
    final nextPinned = {...state.pinned}..remove(id);
    final nextDismissed = {...state.dismissed, id};
    state = (pinned: nextPinned, dismissed: nextDismissed);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setStringList(continuePinnedKey, nextPinned.toList());
    // Keep the list bounded cleanly.
    final trimmed = nextDismissed.length > 60
        ? nextDismissed.skip(nextDismissed.length - 60).toList()
        : nextDismissed.toList();
    await prefs.setStringList(continueDismissedKey, trimmed);
  }

  Future<void> clearDismissed() async {
    state = (pinned: state.pinned, dismissed: const {});
    await ref.read(sharedPreferencesProvider).remove(continueDismissedKey);
  }
}

final continuePrefsProvider =
    NotifierProvider<
      ContinuePrefsNotifier,
      ({Set<String> pinned, Set<String> dismissed})
    >(ContinuePrefsNotifier.new);
