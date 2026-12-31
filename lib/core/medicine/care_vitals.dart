import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../providers/settings_provider.dart';
import '../utils/uuid.dart';
import 'medicine_moments.dart';

/// Everyday health readings logged alongside Care Plans (`Heart`, `BP`, etc.).
enum VitalKind {
  bloodPressure('Blood pressure', 'BP', 'mmHg'),
  bloodSugar('Blood sugar', 'Sugar', 'mg/dL'),
  pulse('Pulse', 'Pulse', 'bpm'),
  weight('Weight', 'Weight', 'kg'),
  spo2('SpO2', 'SpO2', '%');

  const VitalKind(this.label, this.shortLabel, this.unit);
  final String label;
  final String shortLabel;
  final String unit;

  bool get needsPair => this == VitalKind.bloodPressure;

  /// Context options shown in a clean picker (never dumped as upfront chips).
  List<String> get contextOptions => switch (this) {
    VitalKind.bloodPressure => const [
      'Morning',
      'Evening',
      'After rest',
      'After walk',
    ],
    VitalKind.bloodSugar => const [
      'Fasting',
      'After meal',
      'Before meal',
      'Bedtime',
    ],
    VitalKind.pulse => const ['Resting', 'Morning', 'After walk', 'Evening'],
    VitalKind.weight => const ['Morning', 'Evening'],
    VitalKind.spo2 => const ['Resting', 'After walk'],
  };

  static VitalKind fromName(String? raw) => values.firstWhere(
    (k) => k.name == raw,
    orElse: () => VitalKind.bloodPressure,
  );
}

/// Informational range tag — never diagnostic.
enum VitalZone {
  typical('Typical'),
  high('Above typical'),
  low('Below typical');

  const VitalZone(this.label);
  final String label;
}

/// Single local health reading persisted in `SharedPreferences` (zero migration).
@immutable
class CareVitalEntry {
  const CareVitalEntry({
    required this.id,
    required this.kind,
    required this.value,
    this.secondaryValue,
    this.contextLabel = '',
    this.note = '',
    this.planId,
    required this.recordedAt,
    required this.updatedAt,
  });

  final String id;
  final VitalKind kind;

  /// Primary value: systolic (BP), glucose, bpm, kg, or SpO2 %.
  final double value;

  /// Secondary value: diastolic for Blood pressure.
  final double? secondaryValue;

  /// Short timing label such as `Morning` or `Fasting`.
  final String contextLabel;
  final String note;

  /// Optional linked `CarePlanTable.id`.
  final int? planId;
  final DateTime recordedAt;
  final DateTime updatedAt;

  /// Crisp formatted numeric readout (`122/78 mmHg`, `98 mg/dL`, `72.4 kg`).
  String get displayValue {
    String fmt(double v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    if (kind.needsPair && secondaryValue != null) {
      return '${fmt(value)}/${fmt(secondaryValue!)} ${kind.unit}';
    }
    return '${fmt(value)} ${kind.unit}';
  }

  String get shortValue {
    String fmt(double v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    if (kind.needsPair && secondaryValue != null) {
      return '${fmt(value)}/${fmt(secondaryValue!)}';
    }
    return fmt(value);
  }

  /// Gentle, non-diagnostic reference indicator for common adult ranges.
  VitalZone get zone {
    switch (kind) {
      case VitalKind.bloodPressure:
        final dia = secondaryValue ?? 0;
        if (value >= 140 || dia >= 90) return VitalZone.high;
        if (value < 90 || (dia > 0 && dia < 60)) return VitalZone.low;
        return VitalZone.typical;
      case VitalKind.bloodSugar:
        final isPostMeal = contextLabel.toLowerCase().contains('after');
        if (isPostMeal) {
          if (value >= 180) return VitalZone.high;
          if (value < 70) return VitalZone.low;
          return VitalZone.typical;
        }
        if (value >= 126) return VitalZone.high;
        if (value < 70) return VitalZone.low;
        return VitalZone.typical;
      case VitalKind.pulse:
        if (value > 100) return VitalZone.high;
        if (value < 50) return VitalZone.low;
        return VitalZone.typical;
      case VitalKind.spo2:
        if (value < 94) return VitalZone.low;
        return VitalZone.typical;
      case VitalKind.weight:
        return VitalZone.typical;
    }
  }

  CareVitalEntry copyWith({
    VitalKind? kind,
    double? value,
    double? secondaryValue,
    bool clearSecondary = false,
    String? contextLabel,
    String? note,
    int? planId,
    bool clearPlanId = false,
    DateTime? recordedAt,
    DateTime? updatedAt,
  }) => CareVitalEntry(
    id: id,
    kind: kind ?? this.kind,
    value: value ?? this.value,
    secondaryValue: clearSecondary
        ? null
        : (secondaryValue ?? this.secondaryValue),
    contextLabel: contextLabel ?? this.contextLabel,
    note: note ?? this.note,
    planId: clearPlanId ? null : (planId ?? this.planId),
    recordedAt: recordedAt ?? this.recordedAt,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'value': value,
    if (secondaryValue != null) 'secondaryValue': secondaryValue,
    'contextLabel': contextLabel,
    'note': note,
    if (planId != null) 'planId': planId,
    'recordedAt': recordedAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory CareVitalEntry.fromJson(Map<String, dynamic> j) => CareVitalEntry(
    id: j['id'] as String,
    kind: VitalKind.fromName(j['kind'] as String?),
    value: (j['value'] as num).toDouble(),
    secondaryValue: (j['secondaryValue'] as num?)?.toDouble(),
    contextLabel: (j['contextLabel'] as String?) ?? '',
    note: (j['note'] as String?) ?? '',
    planId: (j['planId'] as num?)?.toInt(),
    recordedAt: DateTime.parse(j['recordedAt'] as String),
    updatedAt:
        DateTime.tryParse((j['updatedAt'] as String?) ?? '') ?? DateTime.now(),
  );
}

/// Validates a vital reading cleanly before saving.
String? validateVitalInput({
  required VitalKind kind,
  required String primaryText,
  String secondaryText = '',
}) {
  final primary = double.tryParse(primaryText.trim());
  if (primary == null || !primary.isFinite || primary <= 0) {
    return kind.needsPair
        ? 'Enter systolic value (e.g. 120).'
        : 'Enter a valid reading.';
  }
  switch (kind) {
    case VitalKind.bloodPressure:
      if (primary < 50 || primary > 280) {
        return 'Systolic must be between 50 and 280.';
      }
      final dia = double.tryParse(secondaryText.trim());
      if (dia == null || !dia.isFinite || dia < 30 || dia > 180) {
        return 'Enter diastolic value (30–180).';
      }
      if (dia >= primary) {
        return 'Diastolic must be lower than systolic.';
      }
    case VitalKind.bloodSugar:
      if (primary < 20 || primary > 700) {
        return 'Sugar must be between 20 and 700 mg/dL.';
      }
    case VitalKind.pulse:
      if (primary < 25 || primary > 240) {
        return 'Pulse must be between 25 and 240 bpm.';
      }
    case VitalKind.weight:
      if (primary < 1 || primary > 400) {
        return 'Weight must be between 1 and 400 kg.';
      }
    case VitalKind.spo2:
      if (primary < 50 || primary > 100) {
        return 'SpO2 must be between 50% and 100%.';
      }
  }
  return null;
}

/// Most recent reading per [VitalKind].
Map<VitalKind, CareVitalEntry> latestVitalsByKind(
  List<CareVitalEntry> entries,
) {
  final sorted = [...entries]
    ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
  final map = <VitalKind, CareVitalEntry>{};
  for (final e in sorted) {
    map.putIfAbsent(e.kind, () => e);
  }
  return map;
}

/// Builds a crisp, pharmacy-ready refill shopping list grouped by Care Plan.
String pharmacyBuyListText({
  required List<Medicine> medicines,
  required Map<int, String> planTitles,
  required DateTime now,
  int withinDays = 7,
}) {
  final low = runningLow(medicines, now, within: withinDays);
  if (low.isEmpty) {
    return 'All tracked medicines look stocked for the next $withinDays days.';
  }
  final grouped = <String, List<(Medicine, int)>>{};
  for (final item in low) {
    final m = item.$1;
    final group =
        (m.carePlanId != null ? planTitles[m.carePlanId!] : null) ??
        'Everyday care';
    (grouped[group] ??= []).add(item);
  }
  final buf = StringBuffer()
    ..writeln('Pharmacy refill list (${DateFormat('d MMM').format(now)})')
    ..writeln();
  final keys = grouped.keys.toList()..sort();
  for (final k in keys) {
    buf.writeln(k);
    for (final (m, daysLeft) in grouped[k]!) {
      final leftLabel = m.stockCount != null ? '${m.stockCount} left' : 'low';
      final when = daysLeft <= 0
          ? 'out now'
          : daysLeft == 1
          ? '1 day left'
          : '$daysLeft days left';
      final dose = m.dosage.trim().isNotEmpty ? ' · ${m.dosage.trim()}' : '';
      buf.writeln('• ${m.name}$dose ($leftLabel, $when)');
    }
    buf.writeln();
  }
  buf.write('— from Ascent Care');
  return buf.toString();
}

/// Builds a concise doctor-visit summary combining vitals + active meds.
String doctorSummaryText({
  required List<Medicine> medicines,
  required Map<int, String> planTitles,
  required List<CareVitalEntry> vitals,
  required DateTime now,
}) {
  final buf = StringBuffer()
    ..writeln('Health summary (${DateFormat('d MMM yyyy').format(now)})')
    ..writeln();
  final latest = latestVitalsByKind(vitals);
  if (latest.isNotEmpty) {
    buf.writeln('Latest readings');
    for (final k in VitalKind.values) {
      final e = latest[k];
      if (e == null) continue;
      final ctx = e.contextLabel.isNotEmpty ? ' (${e.contextLabel})' : '';
      final when = DateFormat('d MMM').format(e.recordedAt);
      buf.writeln('• ${k.label}: ${e.displayValue}$ctx — $when');
    }
    buf.writeln();
  }
  final active = medicines.where((m) => m.isActive).toList();
  if (active.isNotEmpty) {
    final grouped = <String, List<Medicine>>{};
    for (final m in active) {
      final group =
          (m.carePlanId != null ? planTitles[m.carePlanId!] : null) ??
          'Everyday care';
      (grouped[group] ??= []).add(m);
    }
    buf.writeln('Active medicines');
    for (final k in grouped.keys.toList()..sort()) {
      buf.writeln('[$k]');
      for (final m in grouped[k]!) {
        final dose = m.dosage.trim().isNotEmpty ? ' ${m.dosage.trim()}' : '';
        buf.writeln('• ${m.name}$dose');
      }
    }
    buf.writeln();
  }
  buf.write('— from Ascent Care');
  return buf.toString();
}

const careVitalsPrefKey = 'care_vitals_v1';

class CareVitalsNotifier extends Notifier<List<CareVitalEntry>> {
  @override
  List<CareVitalEntry> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(careVitalsPrefKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      final parsed = list
          .whereType<Map<String, dynamic>>()
          .map(CareVitalEntry.fromJson)
          .toList();
      parsed.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _persist(List<CareVitalEntry> next) async {
    final sorted = [...next]
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    state = sorted;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(
      careVitalsPrefKey,
      jsonEncode([for (final e in sorted) e.toJson()]),
    );
  }

  Future<CareVitalEntry> add({
    required VitalKind kind,
    required double value,
    double? secondaryValue,
    String contextLabel = '',
    String note = '',
    int? planId,
    DateTime? recordedAt,
  }) async {
    final now = DateTime.now();
    final entry = CareVitalEntry(
      id: newUuid(),
      kind: kind,
      value: value,
      secondaryValue: secondaryValue,
      contextLabel: contextLabel.trim(),
      note: note.trim(),
      planId: planId,
      recordedAt: recordedAt ?? now,
      updatedAt: now,
    );
    await _persist([entry, ...state]);
    return entry;
  }

  Future<void> update(CareVitalEntry updated) async {
    final next = [
      for (final e in state)
        if (e.id == updated.id)
          updated.copyWith(updatedAt: DateTime.now())
        else
          e,
    ];
    await _persist(next);
  }

  Future<CareVitalEntry?> delete(String id) async {
    CareVitalEntry? removed;
    final next = <CareVitalEntry>[];
    for (final e in state) {
      if (e.id == id) {
        removed = e;
      } else {
        next.add(e);
      }
    }
    if (removed == null) return null;
    await _persist(next);
    return removed;
  }

  Future<void> restore(CareVitalEntry entry) async {
    if (state.any((e) => e.id == entry.id)) return;
    await _persist([entry, ...state]);
  }
}

final careVitalsProvider =
    NotifierProvider<CareVitalsNotifier, List<CareVitalEntry>>(
      CareVitalsNotifier.new,
    );
