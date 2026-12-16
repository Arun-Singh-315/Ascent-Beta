import 'package:drift/drift.dart';

// Travel (docs/PRODUCT.md §7): every table has a uuid key, timestamps and a
// soft-delete column so sync can follow.

/// A trip: a name, optional dates, and the people sharing it.
@DataClassName('TripRow')
class TripTable extends Table {
  @override
  String get tableName => 'trips';
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get startDay => dateTime().nullable()();
  DateTimeColumn get endDay => dateTime().nullable()();

  /// Optional budget for the whole trip, in rupees.
  RealColumn get budget => real().nullable()();

  /// When the trip was ended (its summary was shown); null while it runs.
  DateTimeColumn get endedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Someone on a trip. Exactly one person per trip is "you".
@DataClassName('TripPersonRow')
class TripPersonTable extends Table {
  @override
  String get tableName => 'trip_people';
  TextColumn get id => text()();
  TextColumn get tripId => text()();
  TextColumn get name => text()();
  BoolColumn get isMe => boolean().withDefault(const Constant(false))();

  /// Food: veg, nonveg, jain or vegan (null means not asked: eats anything).
  /// Used to split food bills fairly.
  TextColumn get diet => text().nullable()();

  /// Shares drinks bills.
  BoolColumn get drinks => boolean().withDefault(const Constant(false))();

  /// Nights stayed, for splitting stays; null means the whole trip.
  IntColumn get nights => integer().nullable()();

  /// Where they take UPI, e.g. "ravi@okaxis". Only used to pay them.
  TextColumn get upi => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// A place you were: from one tap of "I'm here" (GPS) or typed in.
@DataClassName('VisitRow')
class VisitTable extends Table {
  @override
  String get tableName => 'visits';
  TextColumn get id => text()();

  /// The trip it belongs to, or null for an everyday visit.
  TextColumn get tripId => text().nullable()();
  TextColumn get name => text()();

  /// Area or address line, e.g. "Small Vagator, Goa".
  TextColumn get area => text().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lon => real().nullable()();

  /// When you were there.
  DateTimeColumn get at => dateTime()();

  /// A guess like 'food', 'beach', 'stay', 'sight', 'shop' (or null).
  TextColumn get kind => text().nullable()();

  /// "27°, clear" when it was fetched online.
  TextColumn get weather => text().nullable()();
  TextColumn get note => text().nullable()();
  IntColumn get rating => integer().nullable()();

  /// False while the place still needs a name (captured offline).
  BoolColumn get named => boolean().withDefault(const Constant(true))();

  /// The Home "recent visits" question was answered or skipped.
  BoolColumn get settled => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// A bill: who paid, how much, and (in [TripShareTable]) who shares it.
/// [kind] 'settlement' records a pay-back between two people.
@DataClassName('TripExpenseRow')
class TripExpenseTable extends Table {
  @override
  String get tableName => 'trip_expenses';
  TextColumn get id => text()();
  TextColumn get tripId => text().nullable()();
  TextColumn get visitId => text().nullable()();
  TextColumn get title => text()();
  RealColumn get amount => real()();
  TextColumn get paidBy => text().nullable()();
  TextColumn get kind => text().withDefault(const Constant('expense'))();

  /// food, drinks, stay, transport, tickets, shopping or other.
  TextColumn get category => text().nullable()();

  /// How it was split: equal, diet, drinks, nights or custom.
  TextColumn get splitMode => text().nullable()();

  /// For a diet split: the part of the bill that was veg (everyone shares
  /// it); the rest is shared only by non-veg eaters.
  RealColumn get vegPart => real().nullable()();

  /// The rest of how it was split, as JSON ([BillDetail]), so a saved bill
  /// can be opened and changed.
  TextColumn get detail => text().nullable()();

  /// The payment in Money this bill came from, so it is offered once.
  IntColumn get moneyId => integer().nullable()();
  DateTimeColumn get at => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// One person's part of a bill.
@DataClassName('TripShareRow')
class TripShareTable extends Table {
  @override
  String get tableName => 'trip_expense_shares';
  TextColumn get id => text()();
  TextColumn get expenseId => text()();
  TextColumn get personId => text()();
  RealColumn get amount => real()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// A photo attached to a visit, copied into the app's private folder.
@DataClassName('VisitPhotoRow')
class VisitPhotoTable extends Table {
  @override
  String get tableName => 'visit_photos';
  TextColumn get id => text()();
  TextColumn get visitId => text()();
  TextColumn get path => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Who was at a place on a trip (for splitting its bills).
@DataClassName('VisitPersonRow')
class VisitPersonTable extends Table {
  @override
  String get tableName => 'visit_people';
  TextColumn get id => text()();
  TextColumn get visitId => text()();
  TextColumn get personId => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Something already booked: a train, flight, bus, taxi, room or other
/// ticket. Filled from the ticket itself or typed in.
@DataClassName('BookingRow')
class BookingTable extends Table {
  @override
  String get tableName => 'trip_bookings';
  TextColumn get id => text()();
  TextColumn get tripId => text()();

  /// train, flight, bus, cab, stay or other.
  TextColumn get kind => text()();

  /// The train, airline, bus company or hotel name.
  TextColumn get title => text()();

  /// Train or flight number.
  TextColumn get number => text().nullable()();

  /// PNR or booking number.
  TextColumn get ref => text().nullable()();

  /// confirmed, waiting or cancelled.
  TextColumn get status => text().withDefault(const Constant('confirmed'))();

  /// Departure or check-in; arrival or check-out.
  DateTimeColumn get startAt => dateTime()();
  DateTimeColumn get endAt => dateTime().nullable()();

  /// False when only the date is known, so no made-up time is ever shown.
  BoolColumn get startTimed => boolean().withDefault(const Constant(true))();
  BoolColumn get endTimed => boolean().withDefault(const Constant(true))();
  TextColumn get fromPlace => text().nullable()();
  TextColumn get toPlace => text().nullable()();
  TextColumn get address => text().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lon => real().nullable()();
  TextColumn get phone => text().nullable()();
  RealColumn get price => real().nullable()();

  /// Rooms, class, boarding point or anything else worth keeping.
  TextColumn get note => text().nullable()();

  /// The trip bill and the reminder made from this booking; they go with it.
  TextColumn get expenseId => text().nullable()();
  IntColumn get reminderId => integer().nullable()();

  /// Places near the address, saved so they open without signal (JSON).
  TextColumn get nearby => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// One person's coach and berth, or seat, on a booking.
@DataClassName('BookingSeatRow')
class BookingSeatTable extends Table {
  @override
  String get tableName => 'trip_booking_seats';
  TextColumn get id => text()();
  TextColumn get bookingId => text()();

  /// The trip person, when the name on the ticket matched one.
  TextColumn get personId => text().nullable()();
  TextColumn get name => text().nullable()();
  TextColumn get coach => text().nullable()();
  TextColumn get seat => text().nullable()();

  /// confirmed, waiting, rac or cancelled.
  TextColumn get status => text().withDefault(const Constant('confirmed'))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// The original ticket (PDF or photo). The bytes live here, not in a loose
/// file, so a backup carries them too.
@DataClassName('BookingFileRow')
class BookingFileTable extends Table {
  @override
  String get tableName => 'trip_booking_files';
  TextColumn get id => text()();
  TextColumn get bookingId => text()();
  TextColumn get name => text()();

  /// SHA-256 of the bytes: the same file is never kept twice.
  TextColumn get hash => text()();
  BlobColumn get bytes => blob()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// A place to see on a trip, planned for a day or still open.
@DataClassName('TripStopRow')
class TripStopTable extends Table {
  @override
  String get tableName => 'trip_stops';
  TextColumn get id => text()();
  TextColumn get tripId => text()();
  TextColumn get name => text()();
  TextColumn get about => text().nullable()();
  TextColumn get photo => text().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lon => real().nullable()();
  DateTimeColumn get day => dateTime().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  /// Planned start in minutes after midnight, and how long to give it.
  IntColumn get startMin => integer().nullable()();
  IntColumn get minutes => integer().nullable()();

  /// Asked for by name, so planning again never drops it.
  BoolColumn get must => boolean().withDefault(const Constant(false))();
  DateTimeColumn get doneAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// One line on a trip's lists: something to pack, settle or remember.
@DataClassName('TripCheckRow')
class TripCheckTable extends Table {
  @override
  String get tableName => 'trip_checks';
  TextColumn get id => text()();
  TextColumn get tripId => text()();

  /// A `CheckPhase` name, or "nudge" for the evening-before reminder.
  TextColumn get phase => text()();

  /// Which suggestion this is; null when written by hand.
  TextColumn get key => text().nullable()();
  TextColumn get title => text()();

  /// Who on the trip has it.
  TextColumn get personId => text().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  IntColumn get reminderId => integer().nullable()();
  DateTimeColumn get doneAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Where the phone was during a trip, kept on this phone and only while the
/// person has "Follow my trip" on.
@DataClassName('TripPointRow')
class TripPointTable extends Table {
  @override
  String get tableName => 'trip_points';
  TextColumn get id => text()();
  TextColumn get tripId => text()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
  DateTimeColumn get at => dateTime()();

  /// "skip": the person said this stop isn't worth keeping.
  TextColumn get mark => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// What a planned trip is built on: the place, where you leave from, the way
/// there, the pace, and the facts found for it (so it opens without signal).
@DataClassName('TripPlanRow')
class TripPlanTable extends Table {
  @override
  String get tableName => 'trip_plans';

  /// The trip's own id: one plan for each trip.
  TextColumn get id => text()();
  TextColumn get place => text()();
  TextColumn get region => text().nullable()();
  TextColumn get photo => text().nullable()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
  TextColumn get fromPlace => text().nullable()();
  RealColumn get fromLat => real().nullable()();
  RealColumn get fromLon => real().nullable()();

  /// train, fly, bus or drive.
  TextColumn get way => text().nullable()();

  /// slow or full.
  TextColumn get pace => text().withDefault(const Constant('slow'))();

  /// Staying somewhere of their own (home, a friend's, a tent).
  BoolColumn get ownStay => boolean().withDefault(const Constant(false))();

  /// Weather, sun, road and what the place is (JSON).
  TextColumn get facts => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// One day of a trip, remembered: the line written that evening.
@DataClassName('TripDayRow')
class TripDayTable extends Table {
  @override
  String get tableName => 'trip_days';
  TextColumn get id => text()();
  TextColumn get tripId => text()();
  DateTimeColumn get day => dateTime()();
  TextColumn get line => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}
