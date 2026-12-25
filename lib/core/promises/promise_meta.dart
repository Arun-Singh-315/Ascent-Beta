import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/app_navigation.dart';
import '../../features/vault/providers/vault_providers.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../providers/settings_provider.dart';
import 'promise_parser.dart';
import 'promise_service.dart';

const _metaPrefix = 'promise_meta_v1_';
const _popupLastAtKey = 'promise_encouragement_last_at_v1';

/// Visual style of a cluster promise card / detail screen.
enum PromiseViewStyle {
  cleanList,
  checklist,
  compact;

  String get label => switch (this) {
    cleanList => 'Clean list',
    checklist => 'Checklist',
    compact => 'Compact',
  };

  static PromiseViewStyle fromStorage(String? v) => switch (v) {
    'checklist' => checklist,
    'compact' => compact,
    _ => cleanList,
  };
}

/// Lifecycle state for an individual point inside a promise cluster.
enum PromisePointState {
  active,
  paused,
  done;

  String get label => switch (this) {
    active => 'Active',
    paused => 'Paused',
    done => 'Done',
  };

  static PromisePointState fromStorage(String? v) => switch (v) {
    'paused' => paused,
    'done' => done,
    _ => active,
  };
}

/// How often an individual point inside a promise is expected.
enum PromisePointCadence {
  daily,
  weekdays,
  weekly;

  String get label => switch (this) {
    daily => 'Every day',
    weekdays => 'Weekdays',
    weekly => 'Weekly goal',
  };

  static PromisePointCadence fromStorage(String? v) => switch (v) {
    'weekdays' => weekdays,
    'weekly' => weekly,
    _ => daily,
  };
}

/// Voice of the occasional encouragement popup.
enum PromiseEncouragementTone {
  quiet,
  steady;

  String get label => switch (this) {
    quiet => 'Quiet & soft',
    steady => 'Calm & firm',
  };

  static PromiseEncouragementTone fromStorage(String? v) => switch (v) {
    'steady' => steady,
    _ => quiet,
  };
}

/// One dated status + private note logged for a single promise point.
@immutable
class PromisePointLog {
  const PromisePointLog({this.status, this.note = ''});

  /// `'kept'`, `'missed'`, `'skipped'`, or null when only a note was written.
  final String? status;
  final String note;

  bool get isEmpty => (status == null || status!.isEmpty) && note.trim().isEmpty;

  PromisePointLog copyWith({
    String? status,
    bool clearStatus = false,
    String? note,
  }) => PromisePointLog(
    status: clearStatus ? null : (status ?? this.status),
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    if (status != null && status!.isNotEmpty) 's': status,
    if (note.trim().isNotEmpty) 'n': note.trim(),
  };

  factory PromisePointLog.fromJson(Map<String, dynamic> j) => PromisePointLog(
    status: j['s'] as String?,
    note: (j['n'] as String?) ?? '',
  );
}

/// Generates a short, collision-resistant ID for a nested promise point.
String newPromisePointId() {
  final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final r = Random().nextInt(0xFFFF).toRadixString(36);
  return 'pt_${ts}_$r';
}

/// One individually selectable, customizable commitment inside a promise cluster.
@immutable
class PromisePoint {
  const PromisePoint({
    required this.id,
    required this.text,
    this.note = '',
    this.isCore = false,
    this.state = PromisePointState.active,
    this.cadence = PromisePointCadence.daily,
    this.weeklyTarget = 3,
    this.customStartDay,
    this.customEndDay,
    this.dayLogs = const {},
  });

  final String id;
  final String text;

  /// Personal writing specifically about this point (why it matters, triggers, plan).
  final String note;

  /// Quiet priority mark for core non-negotiables inside a cluster.
  final bool isCore;

  final PromisePointState state;
  final PromisePointCadence cadence;

  /// Used when [cadence] is [PromisePointCadence.weekly].
  final int weeklyTarget;

  /// Optional `YYYY-MM-DD` override dates (otherwise inherits parent promise dates).
  final String? customStartDay;
  final String? customEndDay;

  /// Per-day status & reflection notes keyed by `YYYY-MM-DD`.
  final Map<String, PromisePointLog> dayLogs;

  bool get hasNote => note.trim().isNotEmpty;
  bool get hasCustomDates => customStartDay != null || customEndDay != null;

  int get keptCount =>
      dayLogs.values.where((l) => l.status == 'kept').length;

  PromisePointLog? logOn(DateTime d) => dayLogs[promiseDayKey(d)];
  String? statusOn(DateTime d) => dayLogs[promiseDayKey(d)]?.status;

  /// Returns whether this point is active and scheduled on [d].
  bool isDueOn(DateTime d) {
    if (state != PromisePointState.active) return false;
    final key = promiseDayKey(d);
    if (customStartDay != null && key.compareTo(customStartDay!) < 0) {
      return false;
    }
    if (customEndDay != null && key.compareTo(customEndDay!) > 0) {
      return false;
    }
    if (cadence == PromisePointCadence.weekdays) {
      return d.weekday >= DateTime.monday && d.weekday <= DateTime.friday;
    }
    return true;
  }

  /// Short calm rule description shown only when customized beyond defaults.
  String? ruleSummary() {
    final parts = <String>[];
    if (state == PromisePointState.paused) parts.add('Paused');
    if (state == PromisePointState.done) parts.add('Done');
    if (cadence == PromisePointCadence.weekdays) parts.add('Weekdays');
    if (cadence == PromisePointCadence.weekly) {
      parts.add('${weeklyTarget.clamp(1, 7)}×/week');
    }
    if (hasCustomDates) {
      final s = _parseDayKey(customStartDay);
      final e = _parseDayKey(customEndDay);
      final fmt = DateFormat('d MMM');
      if (s != null && e != null) {
        parts.add('${fmt.format(s)}–${fmt.format(e)}');
      } else if (s != null) {
        parts.add('From ${fmt.format(s)}');
      } else if (e != null) {
        parts.add('Until ${fmt.format(e)}');
      }
    }
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }

  PromisePoint copyWith({
    String? text,
    String? note,
    bool? isCore,
    PromisePointState? state,
    PromisePointCadence? cadence,
    int? weeklyTarget,
    String? customStartDay,
    bool clearCustomStart = false,
    String? customEndDay,
    bool clearCustomEnd = false,
    Map<String, PromisePointLog>? dayLogs,
  }) => PromisePoint(
    id: id,
    text: text ?? this.text,
    note: note ?? this.note,
    isCore: isCore ?? this.isCore,
    state: state ?? this.state,
    cadence: cadence ?? this.cadence,
    weeklyTarget: weeklyTarget ?? this.weeklyTarget,
    customStartDay: clearCustomStart
        ? null
        : (customStartDay ?? this.customStartDay),
    customEndDay: clearCustomEnd ? null : (customEndDay ?? this.customEndDay),
    dayLogs: dayLogs ?? this.dayLogs,
  );

  PromisePoint withDayLog(DateTime day, PromisePointLog log) {
    final k = promiseDayKey(day);
    final next = Map<String, PromisePointLog>.from(dayLogs);
    if (log.isEmpty) {
      next.remove(k);
    } else {
      next[k] = log;
    }
    return copyWith(dayLogs: next);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    if (note.trim().isNotEmpty) 'note': note.trim(),
    if (isCore) 'core': true,
    if (state != PromisePointState.active) 'state': state.name,
    if (cadence != PromisePointCadence.daily) 'cadence': cadence.name,
    if (cadence == PromisePointCadence.weekly) 'wk': weeklyTarget.clamp(1, 7),
    if (customStartDay != null) 'cs': customStartDay,
    if (customEndDay != null) 'ce': customEndDay,
    if (dayLogs.isNotEmpty)
      'logs': {
        for (final e in dayLogs.entries)
          if (!e.value.isEmpty) e.key: e.value.toJson(),
      },
  };

  factory PromisePoint.fromJson(Map<String, dynamic> j) => PromisePoint(
    id: (j['id'] as String?)?.trim().isNotEmpty == true
        ? j['id'] as String
        : newPromisePointId(),
    text: (j['text'] as String?) ?? '',
    note: (j['note'] as String?) ?? '',
    isCore: j['core'] as bool? ?? false,
    state: PromisePointState.fromStorage(j['state'] as String?),
    cadence: PromisePointCadence.fromStorage(j['cadence'] as String?),
    weeklyTarget: (j['wk'] as num?)?.toInt().clamp(1, 7) ?? 3,
    customStartDay: j['cs'] as String?,
    customEndDay: j['ce'] as String?,
    dayLogs: {
      if (j['logs'] is Map)
        for (final e in (j['logs'] as Map).entries)
          if (e.value is Map)
            '${e.key}': PromisePointLog.fromJson(
              Map<String, dynamic>.from(e.value as Map),
            ),
    },
  );
}

DateTime? _parseDayKey(String? key) {
  if (key == null || key.length != 10) return null;
  final parts = key.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// Personal metadata for one promise (code word privacy alias, lock flag,
/// encouragement toggle & tone, formatting style, merged origins, private
/// night reflections, and cluster points with per-point micro-management logs).
/// Stored in SharedPreferences per promise ID — zero Drift migrations, and
/// automatically carried by `BackupService`.
@immutable
class PromiseMeta {
  const PromiseMeta({
    this.codeWord,
    this.isLocked = false,
    this.encouragementEnabled = true,
    this.encouragementTone = PromiseEncouragementTone.quiet,
    this.viewStyle = PromiseViewStyle.cleanList,
    this.rawText,
    this.proseNote,
    this.hasExplicitHeading = true,
    this.points = const [],
    this.mergedFrom = const [],
    this.nightNotes = const {},
  });

  /// Alias shown on Home first card, notifications, and encouragement popups
  /// so the real promise stays private.
  final String? codeWord;

  /// When true, the real promise text, nested points, & notes stay hidden behind
  /// biometrics / Vault PIN.
  final bool isLocked;

  /// Whether this promise may trigger occasional app-open encouragement popups.
  final bool encouragementEnabled;

  final PromiseEncouragementTone encouragementTone;

  /// Visual layout chosen for cluster points.
  final PromiseViewStyle viewStyle;

  /// Preserved raw user input so editing raw text never feels lossy.
  final String? rawText;

  /// Quiet optional prose paragraph extracted from mixed thoughts + bullets.
  final String? proseNote;

  /// False when the user typed only bullet lines without a heading line.
  final bool hasExplicitHeading;

  /// Individually selectable, customizable points inside this promise.
  final List<PromisePoint> points;

  /// Optional quiet list of titles merged into this promise.
  final List<String> mergedFrom;

  /// Private night reflection notes keyed by local day `YYYY-MM-DD`.
  final Map<String, String> nightNotes;

  bool get hasCodeWord => (codeWord?.trim().isNotEmpty ?? false);

  /// True when this promise acts as a multi-point cluster.
  bool get isCluster =>
      points.length >= 2 || (points.isNotEmpty && !hasExplicitHeading);

  List<PromisePoint> get activePoints =>
      points.where((p) => p.state == PromisePointState.active).toList();

  List<PromisePoint> duePointsOn(DateTime d) =>
      points.where((p) => p.isDueOn(d)).toList();

  int keptCountOn(DateTime d) {
    final k = promiseDayKey(d);
    return duePointsOn(d).where((p) => p.dayLogs[k]?.status == 'kept').length;
  }

  /// e.g. `"3/5 kept today"`, or null when there are no due cluster points.
  String? progressSummaryOn(DateTime d) {
    final due = duePointsOn(d);
    if (due.isEmpty) return null;
    final kept = keptCountOn(d);
    return '$kept/${due.length} today';
  }

  /// Reconstructs clean editable multi-line text for raw editing.
  String toEditableRawText(String fallbackTitle) {
    if (points.isEmpty) return rawText?.trim().isNotEmpty == true ? rawText! : fallbackTitle;
    final buf = StringBuffer();
    if (hasExplicitHeading && fallbackTitle.trim().isNotEmpty) {
      buf.writeln(fallbackTitle.trim());
    }
    for (final p in points) {
      buf.writeln('• ${p.text}');
    }
    if (proseNote != null && proseNote!.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln(proseNote!.trim());
    }
    return buf.toString().trimRight();
  }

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
    PromiseEncouragementTone? encouragementTone,
    PromiseViewStyle? viewStyle,
    String? rawText,
    bool clearRawText = false,
    String? proseNote,
    bool clearProseNote = false,
    bool? hasExplicitHeading,
    List<PromisePoint>? points,
    List<String>? mergedFrom,
    Map<String, String>? nightNotes,
  }) => PromiseMeta(
    codeWord: clearCodeWord ? null : (codeWord ?? this.codeWord),
    isLocked: isLocked ?? this.isLocked,
    encouragementEnabled: encouragementEnabled ?? this.encouragementEnabled,
    encouragementTone: encouragementTone ?? this.encouragementTone,
    viewStyle: viewStyle ?? this.viewStyle,
    rawText: clearRawText ? null : (rawText ?? this.rawText),
    proseNote: clearProseNote ? null : (proseNote ?? this.proseNote),
    hasExplicitHeading: hasExplicitHeading ?? this.hasExplicitHeading,
    points: points ?? this.points,
    mergedFrom: mergedFrom ?? this.mergedFrom,
    nightNotes: nightNotes ?? this.nightNotes,
  );

  Map<String, dynamic> toJson() => {
    if (hasCodeWord) 'codeWord': codeWord!.trim(),
    'isLocked': isLocked,
    'encourage': encouragementEnabled,
    if (encouragementTone != PromiseEncouragementTone.quiet)
      'tone': encouragementTone.name,
    if (viewStyle != PromiseViewStyle.cleanList) 'view': viewStyle.name,
    if (rawText != null && rawText!.trim().isNotEmpty) 'raw': rawText!.trim(),
    if (proseNote != null && proseNote!.trim().isNotEmpty)
      'prose': proseNote!.trim(),
    if (!hasExplicitHeading) 'expHead': false,
    if (points.isNotEmpty) 'points': [for (final p in points) p.toJson()],
    if (mergedFrom.isNotEmpty) 'mergedFrom': mergedFrom,
    if (nightNotes.isNotEmpty) 'nightNotes': nightNotes,
  };

  factory PromiseMeta.fromJson(Map<String, dynamic> j) => PromiseMeta(
    codeWord: (j['codeWord'] as String?)?.trim(),
    isLocked: j['isLocked'] as bool? ?? false,
    encouragementEnabled: j['encourage'] as bool? ?? true,
    encouragementTone: PromiseEncouragementTone.fromStorage(j['tone'] as String?),
    viewStyle: PromiseViewStyle.fromStorage(j['view'] as String?),
    rawText: j['raw'] as String?,
    proseNote: j['prose'] as String?,
    hasExplicitHeading: j['expHead'] as bool? ?? true,
    points: [
      for (final x in (j['points'] as List? ?? const []))
        if (x is Map) PromisePoint.fromJson(Map<String, dynamic>.from(x)),
    ],
    mergedFrom: [for (final x in (j['mergedFrom'] as List? ?? const [])) '$x'],
    nightNotes: {
      if (j['nightNotes'] is Map)
        for (final e in (j['nightNotes'] as Map).entries)
          '${e.key}': '${e.value}',
    },
  );
}

/// Reconciles edited point texts against existing [PromisePoint] objects so
/// each point keeps its notes, journal logs, cadence, dates, and state!
List<PromisePoint> reconcilePromisePoints(
  List<PromisePoint> existing,
  List<String> nextTexts,
) {
  final pool = List<PromisePoint>.from(existing);
  final out = <PromisePoint>[];
  for (final raw in nextTexts) {
    final text = raw.trim();
    if (text.isEmpty) continue;
    final lower = text.toLowerCase();
    // 1. Exact case-insensitive match preserves identity & logs completely.
    var matchIdx = pool.indexWhere((p) => p.text.trim().toLowerCase() == lower);
    // 2. Fallback: same starting phrase if user only lightly tweaked wording.
    if (matchIdx == -1 && text.length >= 8) {
      final prefix = lower.substring(0, 8);
      matchIdx = pool.indexWhere(
        (p) => p.text.trim().toLowerCase().startsWith(prefix),
      );
    }
    if (matchIdx != -1) {
      final kept = pool.removeAt(matchIdx);
      out.add(kept.copyWith(text: text));
    } else {
      out.add(PromisePoint(id: newPromisePointId(), text: text));
    }
  }
  return out;
}

/// Builds a [PromiseMeta] from freeform raw input while preserving existing
/// metadata and point journal logs when editing.
PromiseMeta buildMetaFromDraft({
  required String rawInput,
  required ParsedPromiseDraft draft,
  PromiseMeta? previous,
}) {
  final base = previous ?? const PromiseMeta();
  final reconciled = draft.points.isEmpty
      ? const <PromisePoint>[]
      : reconcilePromisePoints(base.points, draft.points);
  return base.copyWith(
    rawText: rawInput.trim(),
    proseNote: draft.proseNote,
    clearProseNote: draft.proseNote == null || draft.proseNote!.trim().isEmpty,
    hasExplicitHeading: draft.hasExplicitHeading,
    points: reconciled,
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

  Future<PromisePoint> addPoint(String text, {String note = ''}) async {
    final pt = PromisePoint(
      id: newPromisePointId(),
      text: text.trim(),
      note: note.trim(),
    );
    await save(state.copyWith(points: [...state.points, pt]));
    return pt;
  }

  Future<void> updatePoint(PromisePoint updated) {
    final next = [
      for (final p in state.points) p.id == updated.id ? updated : p,
    ];
    return save(state.copyWith(points: next));
  }

  Future<void> removePoint(String pointId) {
    final next = state.points.where((p) => p.id != pointId).toList();
    return save(state.copyWith(points: next));
  }

  Future<void> restorePoint(PromisePoint point, int index) {
    final next = List<PromisePoint>.from(state.points);
    final clamped = index.clamp(0, next.length);
    next.insert(clamped, point);
    return save(state.copyWith(points: next));
  }

  Future<void> movePoint(String pointId, int delta) {
    final idx = state.points.indexWhere((p) => p.id == pointId);
    if (idx == -1) return Future.value();
    final target = idx + delta;
    if (target < 0 || target >= state.points.length) return Future.value();
    final next = List<PromisePoint>.from(state.points);
    final item = next.removeAt(idx);
    next.insert(target, item);
    return save(state.copyWith(points: next));
  }

  Future<void> setPointDayLog(
    String pointId,
    DateTime day, {
    String? status,
    bool clearStatus = false,
    String? note,
  }) {
    final next = [
      for (final p in state.points)
        if (p.id == pointId)
          p.withDayLog(
            day,
            (p.logOn(day) ?? const PromisePointLog()).copyWith(
              status: status,
              clearStatus: clearStatus,
              note: note,
            ),
          )
        else
          p,
    ];
    return save(state.copyWith(points: next));
  }

  Future<void> mergeTwoPoints(String keepId, String foldId) {
    final keepIdx = state.points.indexWhere((p) => p.id == keepId);
    final foldIdx = state.points.indexWhere((p) => p.id == foldId);
    if (keepIdx == -1 || foldIdx == -1 || keepIdx == foldIdx) {
      return Future.value();
    }
    final keep = state.points[keepIdx];
    final fold = state.points[foldIdx];
    final combinedNote = [
      if (keep.note.trim().isNotEmpty) keep.note.trim(),
      if (fold.note.trim().isNotEmpty) fold.note.trim(),
    ].join('\n\n');
    final combinedLogs = Map<String, PromisePointLog>.from(fold.dayLogs)
      ..addAll(keep.dayLogs);
    final merged = keep.copyWith(
      text: '${keep.text} · ${fold.text}',
      note: combinedNote,
      isCore: keep.isCore || fold.isCore,
      dayLogs: combinedLogs,
    );
    final next = [
      for (final p in state.points)
        if (p.id == keepId)
          merged
        else if (p.id != foldId)
          p,
    ];
    return save(state.copyWith(points: next));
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

const _quietLines = <String>[
  'You made a quiet vow to yourself. Protect it today — even one calm step counts.',
  'Nobody else has to see this promise. Only you know what keeping it means.',
  'Hold steady. Small discipline today turns into quiet pride tonight.',
  'Just get through today cleanly. Tonight you’ll review it and rest proud.',
];

const _steadyLines = <String>[
  'Don’t trade what you promised yourself for a fleeting moment.',
  'You chose this for a reason. Stay true to the person you’re becoming.',
  'Remember why you started. Keep your word today.',
  'One honest day beats a hundred excuses. Stand by your promise.',
];

String pickEncouragementLine(
  int seed, {
  PromiseEncouragementTone tone = PromiseEncouragementTone.quiet,
}) {
  final pool = tone == PromiseEncouragementTone.steady ? _steadyLines : _quietLines;
  return pool[seed.abs() % pool.length];
}

/// Safe display label helper for notifications/Home/popups (reads SharedPreferences).
String safePromiseLabel(PromiseView view, PromiseMeta meta) =>
    meta.safeLabel(view.title);
