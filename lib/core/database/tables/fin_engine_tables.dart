import 'package:drift/drift.dart';

/// Every message the money engine has seen, exactly once: unique per
/// (source, source record id), and re-delivered copies are caught by
/// [contentHash]. Kept so any transaction can show where it came from.
@DataClassName('FinRawEvent')
class FinRawEventTable extends Table {
  @override
  String get tableName => 'fin_raw_events';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();

  /// sms, notification, email, receipt.
  TextColumn get source => text()();
  TextColumn get sourceRecordId => text()();
  TextColumn get sender => text().withDefault(const Constant(''))();
  TextColumn get body => text()();
  TextColumn get contentHash => text()();
  DateTimeColumn get receivedAt => dateTime()();

  /// pending, parsed, ignored (not a transaction), duplicate (a copy of
  /// another message), failed (could not be processed; kept to retry).
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get parserVersion => integer().withDefault(const Constant(0))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {source, sourceRecordId},
  ];
}

/// What one message said, and which transaction it belongs to.
@DataClassName('FinExtraction')
class FinExtractionTable extends Table {
  @override
  String get tableName => 'fin_extractions';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get rawEventId => integer().unique()();
  TextColumn get source => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text()();

  /// debit or credit.
  TextColumn get direction => text()();

  /// A [FinKind] name.
  TextColumn get kind => text()();
  TextColumn get merchantRaw => text().nullable()();
  TextColumn get merchantKey => text().nullable()();
  TextColumn get accountLast4 => text().nullable()();
  TextColumn get bank => text().nullable()();
  TextColumn get refId => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  IntColumn get balanceMinor => integer().nullable()();
  RealColumn get confidence => real()();

  /// The canonical transaction (finance_transactions.id), once decided.
  IntColumn get transactionId => integer().nullable()();

  /// new, ref, fingerprint, manual.
  TextColumn get matchHow => text().nullable()();
  RealColumn get matchScore => real().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

/// A merchant's clean name and category. [userSet] marks the user's own
/// correction, which the engine never overwrites.
@DataClassName('FinMerchant')
class FinMerchantTable extends Table {
  @override
  String get tableName => 'fin_merchants';

  TextColumn get key => text()();
  TextColumn get name => text()();
  TextColumn get category => text()();
  BoolColumn get userSet => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

/// The user's accounts and cards, learned from their messages.
@DataClassName('FinAccount')
class FinAccountTable extends Table {
  @override
  String get tableName => 'fin_accounts';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();

  /// "bank|last4", unique.
  TextColumn get key => text().unique()();
  TextColumn get bank => text().nullable()();
  TextColumn get last4 => text()();

  /// bank, card, wallet.
  TextColumn get type => text()();
  BoolColumn get isOwn => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

/// Something the engine was unsure about, waiting for the user.
@DataClassName('FinReview')
class FinReviewTable extends Table {
  @override
  String get tableName => 'fin_reviews';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get extractionId => integer().unique()();
  IntColumn get candidateTransactionId => integer().nullable()();

  /// lowConfidence, possibleDuplicate.
  TextColumn get reason => text()();
  TextColumn get note => text().withDefault(const Constant(''))();

  /// open or resolved.
  TextColumn get state => text().withDefault(const Constant('open'))();

  /// confirmed, merged, ignored.
  TextColumn get resolution => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Every automatic or manual change the engine makes, in order.
@DataClassName('FinAudit')
class FinAuditTable extends Table {
  @override
  String get tableName => 'fin_audit_log';

  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get at => dateTime()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get action => text()();
  TextColumn get detail => text().withDefault(const Constant(''))();
}

/// One connected source (SMS, notifications, Gmail...): whether it is on,
/// how far it has read, and how the last sync went.
@DataClassName('FinSourceState')
class FinSourceTable extends Table {
  @override
  String get tableName => 'fin_sources';

  /// A FinSource name.
  TextColumn get source => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();

  /// The oldest message the user chose to import.
  DateTimeColumn get historyFrom => dateTime().nullable()();

  /// The newest message already read; the next sync starts here.
  DateTimeColumn get checkpoint => dateTime().nullable()();
  DateTimeColumn get lastSyncAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();

  /// How many transactions the last sync recorded or joined.
  IntColumn get lastFound => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {source};
}
