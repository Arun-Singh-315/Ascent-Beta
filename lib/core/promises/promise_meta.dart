import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/app_navigation.dart';
import '../../features/vault/providers/vault_providers.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../providers/settings_provider.dart';
import 'promise_service.dart';

const _metaPrefix = 'promise_meta_v1_';
const _popupLastAtKey = 'promise_encouragement_last_at_v1';

/// Personal metadata for one promise (code word privacy alias, lock flag,
/// encouragement toggle, merged origin labels, and private night reflections).
/// Stored in SharedPreferences per promise ID — zero Drift migrations, and
/// automatically carried by `BackupService`.
@immutable
class PromiseMeta {
  const PromiseMeta({
    this.codeWord,
    this.isLocked = false,
    this.encouragementEnabled = true,
    this.mergedFrom = const [],
    this.nightNotes = const {},
  });

  /// Alias shown on Home first card, notifications, and encouragement popups
  /// so the real promise stays private.
  final String? codeWord;

  /// When true, the real promise text & why note stay hidden behind
  /// biometrics / Vault PIN.
  final bool isLocked;

  /// Whether this promise may trigger occasional app-open encouragement popups.
  final bool encouragementEnabled;

  /// Optional quiet list of titles merged into this promise.
  final List<String> mergedFrom;

  /// Private night reflection notes keyed by local day `YYYY-MM-DD`.
  final Map<String, String> nightNotes;

  bool get hasCodeWord => (codeWord?.trim().isNotEmpty ?? false);

  /// Safe label shown on Home, reminders, and locked cards.
  String safeLabel(String realTitle) {
    if (hasCodeWord) return codeWord!.trim();
    if (isLocked) return 'Private promise';
    return realTitle;
  }

  PromiseMeta copyWith({
    String? codeWord,
    bool clearCodeWord = false,
    bool? isLocked,
    bool? encouragementEnabled,
    List<String>? mergedFrom,
    Map<String, String>? nightNotes,
  }) => PromiseMeta(
    codeWord: clearCodeWord ? null : (codeWord ?? this.codeWord),
    isLocked: isLocked ?? this.isLocked,
    encouragementEnabled: encouragementEnabled ?? this.encouragementEnabled,
    mergedFrom: mergedFrom ?? this.mergedFrom,
    nightNotes: nightNotes ?? this.nightNotes,
  );

  Map<String, dynamic> toJson() => {
    if (hasCodeWord) 'codeWord': codeWord!.trim(),
    'isLocked': isLocked,
    'encourage': encouragementEnabled,
    if (mergedFrom.isNotEmpty) 'mergedFrom': mergedFrom,
    if (nightNotes.isNotEmpty) 'nightNotes': nightNotes,
  };

  factory PromiseMeta.fromJson(Map<String, dynamic> j) => PromiseMeta(
    codeWord: (j['codeWord'] as String?)?.trim(),
    isLocked: j['isLocked'] as bool? ?? false,
    encouragementEnabled: j['encourage'] as bool? ?? true,
    mergedFrom: [for (final x in (j['mergedFrom'] as List? ?? const [])) '$x'],
    nightNotes: {
      if (j['nightNotes'] is Map)
        for (final e in (j['nightNotes'] as Map).entries)
          '${e.key}': '${e.value}',
    },
  );
}

String promiseDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Synchronous SharedPreferences-backed store for [PromiseMeta].
class PromiseMetaStore {
  PromiseMetaStore(this._prefs);
  final SharedPreferences _prefs;

  PromiseMeta read(String promiseId) {
    final raw = _prefs.getString('$_metaPrefix$promiseId');
    if (raw == null || raw.isEmpty) return const PromiseMeta();
    try {
      return PromiseMeta.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const PromiseMeta();
    }
  }

  Future<void> save(String promiseId, PromiseMeta meta) =>
      _prefs.setString('$_metaPrefix$promiseId', jsonEncode(meta.toJson()));

  Future<void> delete(String promiseId) =>
      _prefs.remove('$_metaPrefix$promiseId');

  DateTime? get lastEncouragementAt {
    final ms = _prefs.getInt(_popupLastAtKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> markEncouragementShown(DateTime now) =>
      _prefs.setInt(_popupLastAtKey, now.millisecondsSinceEpoch);

  /// Returns true when enough time has passed (≥ 6h) for an occasional calm
  /// app-open encouragement popup.
  bool shouldShowEncouragement(DateTime now, {Random? random}) {
    final last = lastEncouragementAt;
    if (last != null && now.difference(last) < const Duration(hours: 6)) {
      return false;
    }
    final rng = random ?? Random();
    // Occasional touch: ~65% chance when eligible so it feels genuine, not robotic.
    return rng.nextDouble() < 0.65;
  }
}

final promiseMetaStoreProvider = Provider<PromiseMetaStore>(
  (ref) => PromiseMetaStore(ref.watch(sharedPreferencesProvider)),
);

/// Reactive metadata provider for a single promise.
class PromiseMetaNotifier extends Notifier<PromiseMeta> {
  PromiseMetaNotifier(this.promiseId);
  final String promiseId;

  @override
  PromiseMeta build() => ref.watch(promiseMetaStoreProvider).read(promiseId);

  Future<void> save(PromiseMeta next) async {
    state = next;
    await ref.read(promiseMetaStoreProvider).save(promiseId, next);
  }

  Future<void> setNightNote(DateTime day, String note) {
    final clean = note.trim();
    final notes = Map<String, String>.from(state.nightNotes);
    final k = promiseDayKey(day);
    if (clean.isEmpty) {
      notes.remove(k);
    } else {
      notes[k] = clean;
    }
    return save(state.copyWith(nightNotes: notes));
  }
}

final promiseMetaProvider =
    NotifierProvider.family<PromiseMetaNotifier, PromiseMeta, String>(
      PromiseMetaNotifier.new,
    );

/// Unlocks a protected promise using biometrics / Vault PIN.
/// Never blocks if the user hasn't set up a Vault PIN yet.
Future<bool> ensurePromiseUnlocked(BuildContext context, WidgetRef ref) async {
  if (ref.read(vaultSessionUnlockedProvider)) return true;
  final security = ref.read(vaultSecurityServiceProvider);
  final hasPin = await security.hasMasterPin();
  if (!hasPin) {
    ref.read(vaultSessionUnlockedProvider.notifier).unlock();
    return true;
  }
  final ok = await security.authenticateBiometrics(
    reason: 'Unlock to view your private promise',
  );
  if (ok) {
    ref.read(vaultSessionUnlockedProvider.notifier).unlock();
    return true;
  }
  if (context.mounted) {
    AscentSnackBar.show(
      context,
      message: 'Unlock Vault with your PIN to reveal this promise.',
      actionLabel: 'Open Vault',
      onAction: () => context.open('/vault'),
    );
  }
  return false;
}

/// Grounded, human encouragement lines shown in the occasional center popup.
const _encouragementLines = <String>[
  'You made a quiet vow to yourself. Protect it today — even one calm step counts.',
  'Nobody else has to see this promise. Only you know what keeping it means.',
  'Hold steady. Small discipline today turns into quiet pride tonight.',
  'Don’t trade what you promised yourself for a fleeting moment.',
  'Just get through today cleanly. Tonight you’ll review it and rest proud.',
  'You chose this for a reason. Stay true to the person you’re becoming.',
];

String pickEncouragementLine(int seed) =>
    _encouragementLines[seed.abs() % _encouragementLines.length];

/// Safe display label helper for notifications/Home/popups (reads SharedPreferences).
String safePromiseLabel(PromiseView view, PromiseMeta meta) =>
    meta.safeLabel(view.title);
