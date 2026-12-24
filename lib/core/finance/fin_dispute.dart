import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../providers/settings_provider.dart';
import 'fin_engine.dart';
import 'fin_merchants.dart';
import 'fin_types.dart';

/// Verification & dispute state stored cleanly in `tx.notes` metadata tags
/// so zero DB schema migrations are needed and every change is reversible.
enum TxVerifyState { normal, confirmed, wrongEntry, disputed, refunded }

final _stateTagRe = RegExp(
  r'\[ascent:(confirmed|wrong_entry|disputed|refunded)\]',
);
final _complaintTagRe = RegExp(r'\[complaint:([^\]]+)\]');

String? _tagFor(TxVerifyState s) => switch (s) {
  TxVerifyState.normal => null,
  TxVerifyState.confirmed => '[ascent:confirmed]',
  TxVerifyState.wrongEntry => '[ascent:wrong_entry]',
  TxVerifyState.disputed => '[ascent:disputed]',
  TxVerifyState.refunded => '[ascent:refunded]',
};

TxVerifyState txVerifyStateOf(FinanceTransaction tx) {
  final notes = tx.notes ?? '';
  final m = _stateTagRe.firstMatch(notes);
  return switch (m?.group(1)) {
    'confirmed' => TxVerifyState.confirmed,
    'wrong_entry' => TxVerifyState.wrongEntry,
    'disputed' => TxVerifyState.disputed,
    'refunded' => TxVerifyState.refunded,
    _ => TxVerifyState.normal,
  };
}

String? complaintNumberOf(String? notes) {
  if (notes == null || notes.isEmpty) return null;
  final raw = _complaintTagRe.firstMatch(notes)?.group(1)?.trim();
  return (raw == null || raw.isEmpty) ? null : raw;
}

/// Strips internal `[ascent:...]` / `[complaint:...]` tags so notes stay human.
String visibleTxNote(String? notes) {
  if (notes == null || notes.isEmpty) return '';
  return notes
      .replaceAll(_stateTagRe, '')
      .replaceAll(_complaintTagRe, '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
}

/// Updates internal tags in [notes] while preserving any user-written note.
String? withTxVerifyMeta(
  String? notes, {
  TxVerifyState? state,
  String? complaintNumber,
  bool clearComplaint = false,
}) {
  final base = visibleTxNote(notes);
  final existingState = switch (_stateTagRe.firstMatch(notes ?? '')?.group(1)) {
    'confirmed' => TxVerifyState.confirmed,
    'wrong_entry' => TxVerifyState.wrongEntry,
    'disputed' => TxVerifyState.disputed,
    'refunded' => TxVerifyState.refunded,
    _ => TxVerifyState.normal,
  };
  final nextState = state ?? existingState;
  final nextComplaint = clearComplaint
      ? null
      : (complaintNumber?.trim() ?? complaintNumberOf(notes));

  final parts = <String>[
    if (base.isNotEmpty) base,
    if (_tagFor(nextState) != null) _tagFor(nextState)!,
    if (nextComplaint != null && nextComplaint.isNotEmpty)
      '[complaint:${nextComplaint.replaceAll(']', '')}]',
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

final _alertPattern = RegExp(
  r'\b(report cyber ?fraud|cyber ?fraud|cyber ?crime|fraud alert|'
  r'security alert|scam alert|bank advisory|beware of|phishing|'
  r'helpline 1930|do not share|never share|unauthori[sz]ed alert)\b',
  caseSensitive: false,
);

/// True when a merchant title or SMS text looks like a bank warning or fraud
/// awareness message rather than a real shop/person.
bool looksLikeAlertText(String text) => _alertPattern.hasMatch(text);

/// Whether [tx] should appear in the amber "Check this payment" alert card.
bool looksSuspiciousPayment(FinanceTransaction tx, {int? medianMinor}) {
  final state = txVerifyStateOf(tx);
  if (state != TxVerifyState.normal) return false;
  final line = FinEngine.lineOf(tx);
  if (!line.kind.isSpending) return false;

  if (looksLikeAlertText(tx.title) ||
      looksLikeAlertText(visibleTxNote(tx.notes))) {
    return true;
  }
  if (tx.origin == 'auto' &&
      medianMinor != null &&
      medianMinor > 0 &&
      line.amountMinor >= 250000 &&
      line.amountMinor >= medianMinor * 3) {
    return true;
  }
  return false;
}

/// Computes the median spending amount in paise across [txns], returning null
/// when fewer than 3 spending entries exist.
int? medianSpendingMinor(Iterable<FinanceTransaction> txns) {
  final amounts = <int>[
    for (final tx in txns)
      if (FinEngine.lineOf(tx).kind.isSpending)
        FinEngine.lineOf(tx).amountMinor,
  ]..sort();
  if (amounts.length < 3) return null;
  return amounts[amounts.length ~/ 2];
}

/// Short calm reason for the anomaly banner.
String suspiciousReasonOf(FinanceTransaction tx) {
  if (looksLikeAlertText(tx.title) ||
      looksLikeAlertText(visibleTxNote(tx.notes))) {
    return 'Looks like a bank alert, not a shop';
  }
  return 'Unusually large automatic entry';
}

/// Minimal starter defaults shown first in the Add Payment category picker
/// (zero chip walls — users can also type any custom category).
const moneyStarterCategories = <String>[
  FinCategory.food,
  FinCategory.travel,
  FinCategory.bills,
];

const _customCatsKey = 'money_custom_categories_v1';

class CustomMoneyCategoriesNotifier extends Notifier<List<String>> {
  @override
  List<String> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getStringList(_customCatsKey) ?? const [];
  }

  Future<String?> add(String raw) async {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return null;
    final titled = cleaned.length == 1
        ? cleaned.toUpperCase()
        : '${cleaned[0].toUpperCase()}${cleaned.substring(1)}';
    final exists = state.any((c) => c.toLowerCase() == titled.toLowerCase());
    if (exists) {
      return state.firstWhere((c) => c.toLowerCase() == titled.toLowerCase());
    }
    final next = [...state, titled];
    state = next;
    await ref
        .read(sharedPreferencesProvider)
        .setStringList(_customCatsKey, next);
    return titled;
  }
}

final customMoneyCategoriesProvider =
    NotifierProvider<CustomMoneyCategoriesNotifier, List<String>>(
      CustomMoneyCategoriesNotifier.new,
    );

/// Writes reversible verification/dispute decisions directly to
/// `FinanceTransactionTable` (zero schema migrations).
class TxVerificationActions {
  const TxVerificationActions(this.db);
  final AppDatabase db;

  Future<void> _update(
    int id, {
    required String? notes,
    String? kind,
    String? type,
    bool userEdited = true,
  }) => (db.update(db.financeTransactionTable)..where((t) => t.id.equals(id)))
      .write(
        FinanceTransactionTableCompanion(
          notes: Value(notes),
          kind: kind == null ? const Value.absent() : Value(kind),
          type: type == null ? const Value.absent() : Value(type),
          userEdited: Value(userEdited),
        ),
      );

  Future<void> confirm(FinanceTransaction tx) => _update(
    tx.id,
    notes: withTxVerifyMeta(tx.notes, state: TxVerifyState.confirmed),
    kind: FinKind.purchase.name,
    type: 'expense',
  );

  Future<void> markWrongEntry(FinanceTransaction tx) => _update(
    tx.id,
    notes: withTxVerifyMeta(tx.notes, state: TxVerifyState.wrongEntry),
    kind: FinKind.failed.name,
    type: 'transfer',
  );

  Future<void> markDisputed(FinanceTransaction tx, {String? complaintNumber}) =>
      _update(
        tx.id,
        notes: withTxVerifyMeta(
          tx.notes,
          state: TxVerifyState.disputed,
          complaintNumber: complaintNumber,
        ),
        kind: FinKind.failed.name,
        type: 'transfer',
      );

  Future<void> saveComplaintNumber(FinanceTransaction tx, String number) =>
      _update(
        tx.id,
        notes: withTxVerifyMeta(
          tx.notes,
          complaintNumber: number,
          clearComplaint: number.trim().isEmpty,
        ),
      );

  Future<void> markRefunded(FinanceTransaction tx) => _update(
    tx.id,
    notes: withTxVerifyMeta(tx.notes, state: TxVerifyState.refunded),
    kind: FinKind.failed.name,
    type: 'transfer',
  );

  Future<void> restoreExact(FinanceTransaction snapshot) => _update(
    snapshot.id,
    notes: snapshot.notes,
    kind: snapshot.kind,
    type: snapshot.type,
    userEdited: snapshot.userEdited,
  );
}

/// Helper to read saved custom categories directly from [SharedPreferences].
List<String> loadCustomMoneyCategories(SharedPreferences prefs) =>
    prefs.getStringList(_customCatsKey) ?? const [];
