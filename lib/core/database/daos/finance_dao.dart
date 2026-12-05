part of '../app_database.dart';

@DriftAccessor(
  tables: [FinanceTransactionTable, FinanceBudgetTable, SavingsGoalTable],
)
class FinanceDao extends DatabaseAccessor<AppDatabase> with _$FinanceDaoMixin {
  FinanceDao(super.db);

  /// Watch all transactions sorted by date desc.
  Stream<List<FinanceTransaction>> watchAllTransactions() {
    return (select(
      financeTransactionTable,
    )..orderBy([(t) => OrderingTerm.desc(t.date)])).watch();
  }

  /// Watch recent transactions with limit.
  Stream<List<FinanceTransaction>> watchRecentTransactions({int limit = 15}) {
    return (select(financeTransactionTable)
          ..orderBy([(t) => OrderingTerm.desc(t.date)])
          ..limit(limit))
        .watch();
  }

  /// Spending between [from] and [to]: purchases and cash, less refunds
  /// and reversals, never below zero. Transfers, card bill payments and
  /// investments are not spending.
  Stream<double> _watchSpent(DateTime from, DateTime to) {
    final t = financeTransactionTable;
    final signed = t.amount.sum(filter: t.type.equals('expense'));
    final back = t.amount.sum(filter: t.type.equals('refund'));
    final query = selectOnly(t)
      ..addColumns([signed, back])
      ..where(
        t.date.isBiggerOrEqualValue(from) & t.date.isSmallerThanValue(to),
      );
    return query.watchSingle().map((row) {
      final v = (row.read(signed) ?? 0.0) - (row.read(back) ?? 0.0);
      return v < 0 ? 0.0 : v;
    });
  }

  /// Watch today's total spending.
  Stream<double> watchTodaySpending() {
    final now = DateTime.now();
    return _watchSpent(
      DateTime(now.year, now.month, now.day),
      DateTime(now.year, now.month, now.day + 1),
    );
  }

  /// Watch this month's total spending.
  Stream<double> watchMonthSpending(int year, int month) =>
      _watchSpent(DateTime(year, month, 1), DateTime(year, month + 1, 1));

  /// Watch this month's total income.
  Stream<double> watchMonthIncome(int year, int month) {
    final startOfMonth = DateTime(year, month, 1);
    final endOfMonth = DateTime(year, month + 1, 1);

    final amountSum = financeTransactionTable.amount.sum();
    final query = selectOnly(financeTransactionTable)
      ..addColumns([amountSum])
      ..where(
        financeTransactionTable.type.equals('income') &
            financeTransactionTable.date.isBiggerOrEqualValue(startOfMonth) &
            financeTransactionTable.date.isSmallerThanValue(endOfMonth),
      );

    return query.watchSingle().map((row) => row.read(amountSum) ?? 0.0);
  }

  /// Watch category spending for a given month.
  Stream<Map<String, double>> watchCategorySpending(int year, int month) {
    final startOfMonth = DateTime(year, month, 1);
    final endOfMonth = DateTime(year, month + 1, 1);

    final amountSum = financeTransactionTable.amount.sum();
    final categoryCol = financeTransactionTable.category;

    final query = selectOnly(financeTransactionTable)
      ..addColumns([categoryCol, amountSum])
      ..where(
        financeTransactionTable.type.equals('expense') &
            financeTransactionTable.date.isBiggerOrEqualValue(startOfMonth) &
            financeTransactionTable.date.isSmallerThanValue(endOfMonth),
      )
      ..groupBy([categoryCol]);

    return query.watch().map((rows) {
      final map = <String, double>{};
      for (final r in rows) {
        final cat = r.read(categoryCol) ?? 'Other';
        final sum = r.read(amountSum) ?? 0.0;
        map[cat] = sum;
      }
      return map;
    });
  }

  /// Fills the money-engine fields a caller left out: a uuid, the exact
  /// amount in paise and the kind (from the legacy type).
  static FinanceTransactionTableCompanion withEngineFields(
    FinanceTransactionTableCompanion e, {
    bool edited = false,
  }) {
    final now = DateTime.now();
    var out = e;
    // One set of category names everywhere (older names are mapped).
    if (e.category.present) {
      out = out.copyWith(
        category: Value(FinCategory.fromLegacy(e.category.value)),
      );
    }
    if (e.amount.present && !e.amountMinor.present) {
      out = out.copyWith(amountMinor: Value((e.amount.value * 100).round()));
    }
    if (e.type.present && !e.kind.present) {
      out = out.copyWith(
        kind: Value(switch (e.type.value) {
          'income' => 'income',
          'transfer' => 'transfer',
          'refund' => 'refund',
          _ => 'purchase',
        }),
      );
    }
    if (edited) {
      out = out.copyWith(userEdited: const Value(true));
    } else if (!e.uuid.present) {
      out = out.copyWith(uuid: Value(newUuid()));
    }
    return out.copyWith(updatedAt: Value(now));
  }

  /// Insert transaction. Every writer comes through here, so every row
  /// has its uuid, exact amount and kind.
  Future<int> insertTransaction(FinanceTransactionTableCompanion entry) {
    return into(financeTransactionTable).insert(withEngineFields(entry));
  }

  /// Saves the user's edit: only the fields given change, and the row is
  /// marked as edited so the engine never overwrites it.
  Future<bool> updateTransaction(FinanceTransactionTableCompanion entry) async {
    final id = entry.id.value;
    final n =
        await (update(
          financeTransactionTable,
        )..where((t) => t.id.equals(id))).write(
          withEngineFields(
            entry.copyWith(id: const Value.absent()),
            edited: true,
          ),
        );
    return n > 0;
  }

  /// Puts a deleted transaction back exactly as it was (Undo), with its
  /// links to the messages it was found from.
  Future<void> restoreTransaction(FinanceTransaction tx) async {
    await into(financeTransactionTable).insert(tx.toCompanion(true));
    await customStatement(
      "UPDATE fin_extractions SET match_how = 'restored' WHERE transaction_id = ? AND match_how = 'deleted'",
      [tx.id],
    );
  }

  /// Delete transaction. What the engine found it from stays on record, so
  /// the same payment is not found again.
  Future<int> deleteTransaction(int id) async {
    await customStatement(
      "UPDATE fin_extractions SET match_how = 'deleted' WHERE transaction_id = ?",
      [id],
    );
    return (delete(
      financeTransactionTable,
    )..where((t) => t.id.equals(id))).go();
  }

  // ── Budgets ────────────────────────────────────────────────────────────────

  /// Watch overall monthly budget.
  Stream<FinanceBudget?> watchOverallBudget() {
    return (select(financeBudgetTable)
          ..where((b) => b.category.isNull())
          ..limit(1))
        .watchSingleOrNull();
  }

  /// Set or update overall budget.
  Future<void> setOverallBudget(
    double monthlyLimit, {
    double? dailyLimit,
  }) async {
    final existing = await (select(
      financeBudgetTable,
    )..where((b) => b.category.isNull())).getSingleOrNull();

    if (existing == null) {
      await into(financeBudgetTable).insert(
        FinanceBudgetTableCompanion.insert(
          monthlyLimit: monthlyLimit,
          dailyLimit: Value(dailyLimit),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await update(financeBudgetTable).replace(
        FinanceBudgetTableCompanion(
          id: Value(existing.id),
          monthlyLimit: Value(monthlyLimit),
          dailyLimit: Value(dailyLimit),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  // ── Savings Goals ──────────────────────────────────────────────────────────

  Stream<List<SavingsGoal>> watchSavingsGoals() {
    return (select(
      savingsGoalTable,
    )..orderBy([(g) => OrderingTerm.desc(g.createdAt)])).watch();
  }

  Future<int> insertSavingsGoal(SavingsGoalTableCompanion entry) {
    return into(savingsGoalTable).insert(entry);
  }

  Future<bool> updateSavingsGoal(SavingsGoalTableCompanion entry) {
    return update(savingsGoalTable).replace(entry);
  }

  Future<int> deleteSavingsGoal(int id) {
    return (delete(savingsGoalTable)..where((g) => g.id.equals(id))).go();
  }
}
