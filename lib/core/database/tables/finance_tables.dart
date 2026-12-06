import 'package:drift/drift.dart';

@DataClassName('FinanceTransaction')
class FinanceTransactionTable extends Table {
  @override
  String get tableName => 'finance_transactions';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  RealColumn get amount => real()();
  // 'expense', 'income', 'transfer'
  TextColumn get type => text().withDefault(const Constant('expense'))();
  // 'Food & Groceries', 'Transport', 'Shopping', 'Education', 'Bills & Subscriptions', 'Health', 'Entertainment', 'Savings', 'Other'
  TextColumn get category => text().withDefault(const Constant('Other'))();
  DateTimeColumn get date => dateTime()();
  // 'UPI', 'Cash', 'Bank Account', 'Credit Card'
  TextColumn get account => text().withDefault(const Constant('UPI'))();
  TextColumn get notes => text().nullable()();
  BoolColumn get isRecurring => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // ── Money engine (v33) ──────────────────────────────────────────────────
  // Older rows are backfilled by the migration; [amount] stays in step for
  // readers that still use it.

  TextColumn get uuid => text().nullable()();

  /// Exact amount in minor units (paise).
  IntColumn get amountMinor => integer().nullable()();
  TextColumn get currency => text().withDefault(const Constant('INR'))();

  /// A FinKind name: what the transaction is and how it counts.
  TextColumn get kind => text().nullable()();
  TextColumn get merchantKey => text().nullable()();
  TextColumn get accountLast4 => text().nullable()();
  TextColumn get refId => text().nullable()();

  /// manual (typed by the user) or auto (found by the engine).
  TextColumn get origin => text().withDefault(const Constant('manual'))();

  /// The user changed it; the engine never overwrites their fields.
  BoolColumn get userEdited => boolean().withDefault(const Constant(false))();

  /// For a refund or reversal: the purchase it gives back.
  IntColumn get relatedTransactionId => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@DataClassName('FinanceBudget')
class FinanceBudgetTable extends Table {
  @override
  String get tableName => 'finance_budgets';

  IntColumn get id => integer().autoIncrement()();
  // null = overall monthly budget, or specific category name
  TextColumn get category => text().nullable()();
  RealColumn get monthlyLimit => real()();
  RealColumn get dailyLimit => real().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

@DataClassName('SavingsGoal')
class SavingsGoalTable extends Table {
  @override
  String get tableName => 'savings_goals';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 150)();
  RealColumn get targetAmount => real()();
  RealColumn get savedAmount => real().withDefault(const Constant(0.0))();
  DateTimeColumn get targetDate => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}
