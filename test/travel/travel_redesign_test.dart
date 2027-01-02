import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/notifications/travel_checklist_alerts.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/doc_validation.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_providers.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/trip_checklist_engine.dart';
import 'package:ascent/core/travel/trip_itinerary.dart';
import 'package:ascent/core/travel/trip_scope_infer.dart';
import 'package:ascent/features/travel/redesign/travel_hub_screen.dart';
import 'package:ascent/features/travel/redesign/trip_bills_screen.dart';
import 'package:ascent/features/travel/redesign/trip_bookings_screen.dart';
import 'package:ascent/features/travel/redesign/trip_checklist_screen.dart';
import 'package:ascent/features/travel/redesign/trip_cockpit_screen.dart';
import 'package:ascent/features/travel/redesign/trip_docs_screen.dart';
import 'package:ascent/features/travel/redesign/trip_local_plan_screen.dart';
import 'package:ascent/features/travel/redesign/trip_recap_screen.dart';
import 'package:ascent/features/travel/redesign/trip_scan_screen.dart';
import 'package:ascent/features/travel/redesign/trip_setup_flow_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late TravelService travel;
  late BookingService bookingSvc;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    travel = TravelService(db);
    bookingSvc = BookingService(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('Auto-inference & naming', () {
    test('infers Domestic vs International locally without wasting a step', () {
      expect(inferScopeFromPlace('Delhi'), TripScope.domestic);
      expect(inferScopeFromPlace('New Delhi, India'), TripScope.domestic);
      expect(inferScopeFromPlace('Bangkok'), TripScope.international);
      expect(inferScopeFromPlace('Dubai, UAE'), TripScope.international);
      expect(inferScopeFromPlace('Zxyqvland'), isNull);
    });

    test('infers purpose naturally from user words', () {
      expect(inferPurposeFromText('Summer beach wedding'), TripPurpose.wedding);
      expect(inferPurposeFromText('Client summit'), TripPurpose.work);
      expect(inferPurposeFromText('Doctor checkup'), TripPurpose.medical);
      expect(inferPurposeFromText('Kedarnath yatra'), TripPurpose.pilgrimage);
      expect(
        defaultTripTitle(
          city: 'Jaipur',
          purpose: TripPurpose.wedding,
          customReason: 'Royal wedding weekend',
        ),
        'Royal wedding weekend',
      );
    });
  });

  group('Document validation, masking & auto-lock default', () {
    test('validates file extension, empty bytes, and 25MB limit', () {
      expect(
        validateDocFile(fileName: 'aadhaar.pdf', sizeBytes: 1200).ok,
        isTrue,
      );
      expect(
        validateDocFile(fileName: 'invite.JPG', sizeBytes: 2048).ok,
        isTrue,
      );
      expect(validateDocFile(fileName: 'bad.exe', sizeBytes: 100).ok, isFalse);
      expect(validateDocFile(fileName: 'empty.pdf', sizeBytes: 0).ok, isFalse);
      expect(
        validateDocFile(fileName: 'huge.pdf', sizeBytes: 26 * 1024 * 1024).ok,
        isFalse,
      );
    });

    test('checks expiry including Passport 6-month rule', () {
      final ref = DateTime(2026, 12, 19);
      expect(
        checkDocExpiry(
          docKey: 'passport',
          expiry: DateTime(2026, 12, 10),
          refDate: ref,
        ),
        DocExpiryHealth.expired,
      );
      expect(
        checkDocExpiry(
          docKey: 'passport',
          expiry: DateTime(2027, 4, 1),
          refDate: ref,
        ),
        DocExpiryHealth.expiringSoon,
      );
      expect(
        checkDocExpiry(
          docKey: 'passport',
          expiry: DateTime(2028, 1, 1),
          refDate: ref,
        ),
        DocExpiryHealth.valid,
      );
    });

    test(
      'auto-locks Government IDs by default and masks reference numbers',
      () {
        expect(isGovernmentIdSlot('id_proof'), isTrue);
        expect(isGovernmentIdSlot('passport'), isTrue);
        expect(isGovernmentIdSlot('visa'), isTrue);
        expect(isGovernmentIdSlot('wedding_invite'), isFalse);
        expect(maskReference('1234 5678 4821'), '•••• 4821');
        expect(
          maskReference('1234 5678 4821', revealed: true),
          '1234 5678 4821',
        );
      },
    );
  });

  group('Multi-city overnight end-to-end scenario', () {
    test(
      'handles 17th overnight train, 18–19 event, 19th onward flight & time-split checklist',
      () async {
        final tripId = await travel.createTrip(
          name: 'Annual summit',
          start: DateTime(2026, 12, 18),
          end: DateTime(2026, 12, 19),
          budget: 15000,
        );
        await bookingSvc.save(
          TicketDraft(
            kind: BookingKind.train,
            title: 'Bhopal → Delhi Express',
            from: 'Bhopal',
            to: 'Delhi',
            start: DateTime(2026, 12, 17, 21, 0),
            end: DateTime(2026, 12, 18, 7, 30),
          ),
          tripId: tripId,
        );
        await bookingSvc.save(
          TicketDraft(
            kind: BookingKind.flight,
            title: 'Delhi → Bangalore 6E',
            from: 'Delhi',
            to: 'Bangalore',
            start: DateTime(2026, 12, 19, 18, 0),
          ),
          tripId: tripId,
        );

        final trip = (await travel.trip(tripId))!;
        final bookings = await bookingSvc.bookings(tripId: tripId);
        final it = TripItinerary(
          tripId: tripId,
          purpose: TripPurpose.wedding,
          scope: TripScope.domestic,
          stops: const ['Delhi'],
          roundTrip: false,
          onwardCity: 'Bangalore',
          skippedSteps: const {'stay'},
          prepItems: const [
            TripPrepItem(
              id: 'prep1',
              title: 'Confirm venue check-in',
              category: TripPrepCategory.buy,
              timing: TripPrepTiming.now,
            ),
            TripPrepItem(
              id: 'pack1',
              title: 'Pack charger & shoes',
              category: TripPrepCategory.carry,
              timing: TripPrepTiming.nightBefore,
            ),
          ],
          remindOnArrival: true,
          carryPhysicalIdReminder: true,
        );

        // Event dates remain honest as 18–19 Dec, noting 17 Dec overnight departure.
        final dates = tripDisplayDates(trip, bookings);
        expect(dates.primary, '18–19 Dec');
        expect(dates.transitNote, 'Departs 17 Dec');
        expect(tripRouteSummary(it), 'Delhi → Bangalore');

        // Packing stays tucked away on 10 Dec, wakes up on 16 Dec (day before 17th train!).
        expect(
          hasPackingOpened(
            trip: trip,
            it: it,
            bookings: bookings,
            now: DateTime(2026, 12, 10),
          ),
          isFalse,
        );
        expect(
          hasPackingOpened(
            trip: trip,
            it: it,
            bookings: bookings,
            now: DateTime(2026, 12, 16),
          ),
          isTrue,
        );

        // Before-trip summary catches skipped Stay + prep task (NOT packing on 10 Dec).
        final early = computeTripPendingSummary(
          trip: trip,
          it: it,
          bookings: bookings,
          now: DateTime(2026, 12, 10),
        );
        expect(early.bookingsDone, 2);
        expect(early.bookingsTotal, 3);
        expect(early.beforeCount, 2); // Stay + prep task
        expect(early.packOpenCount, 1);

        // Notification planner schedules digest, 16th eve pack + physical ID,
        // 17th morning explicit Start trip, and 18th arrival check-in.
        final moments = TravelChecklistAlerts.planMoments(
          trips: [trip],
          itineraries: {tripId: it},
          bookingsByTrip: {tripId: bookings},
          now: DateTime(2026, 12, 10, 9, 0),
        );
        expect(moments.length, 4);
        expect(moments[1].at, DateTime(2026, 12, 16, 19, 30));
        expect(moments[1].lines.join(' '), contains('physical ID'));
        expect(moments[2].at, DateTime(2026, 12, 17, 8, 30));
        expect(moments[2].title, contains('Ready to start'));
        expect(moments[3].at, DateTime(2026, 12, 18, 10, 30));
      },
    );

    test('TripItinerary JSON round-trips all guided-flow v4 fields', () {
      const original = TripItinerary(
        tripId: 't1',
        skippedSteps: {'stay', 'depart'},
        onwardCity: 'Bangalore',
        localPlanNote: 'Airport Express metro',
        remindOnArrival: true,
        carryPhysicalIdReminder: false,
        unlockedDocOverrides: {'id_proof'},
      );
      final restored = TripItinerary.fromJson('t1', original.toJson());
      expect(restored.skippedSteps, {'stay', 'depart'});
      expect(restored.onwardCity, 'Bangalore');
      expect(restored.localPlanNote, 'Airport Express metro');
      expect(restored.remindOnArrival, isTrue);
      expect(restored.carryPhysicalIdReminder, isFalse);
      expect(restored.unlockedDocOverrides, {'id_proof'});
    });

    test(
      'TripItinerary JSON round-trips customLists & item listId cleanly',
      () {
        const original = TripItinerary(
          tripId: 't2',
          customLists: [
            TripCustomList(id: 'l1', name: 'Shopping'),
            TripCustomList(id: 'l2', name: 'Work gear', isPackList: true),
          ],
          prepItems: [
            TripPrepItem(id: 'i1', title: 'Passport sleeve', listId: 'l1'),
            TripPrepItem(id: 'i2', title: 'Laptop charger', listId: 'l2'),
          ],
        );
        final restored = TripItinerary.fromJson('t2', original.toJson());
        expect(restored.customLists.length, 2);
        expect(restored.customLists[0].name, 'Shopping');
        expect(restored.customLists[1].isPackList, isTrue);
        expect(restored.prepItems[0].listId, 'l1');
        expect(restored.prepItems[1].listId, 'l2');
      },
    );

    test(
      'TripItinerary JSON round-trips cityChapters, currency, fxRate & isDraft',
      () {
        final original = TripItinerary(
          tripId: 't3',
          currencyCode: 'AED',
          fxRateToInr: 23.1,
          isDraft: true,
          cityChapters: [
            TripCityChapter(
              id: 'c1',
              city: 'City A',
              startDay: DateTime(2026, 12, 20),
              endDay: DateTime(2026, 12, 20),
              needsStay: false,
              status: TripCityStatus.done,
              locked: true,
            ),
            const TripCityChapter(
              id: 'c2',
              city: 'City B',
              needsStay: true,
              status: TripCityStatus.active,
            ),
          ],
          prepItems: const [
            TripPrepItem(id: 'p1', title: 'Adapter', cityId: 'c2'),
          ],
          events: const [
            TripEventItem(id: 'e1', title: 'Museum visit', cityId: 'c1'),
          ],
        );
        final restored = TripItinerary.fromJson('t3', original.toJson());
        expect(restored.currencyCode, 'AED');
        expect(restored.fxRateToInr, 23.1);
        expect(restored.isDraft, isTrue);
        expect(restored.cityChapters.length, 2);
        expect(restored.cityChapters[0].needsStay, isFalse);
        expect(restored.cityChapters[0].isReadOnly, isTrue);
        expect(restored.activeCityChapter?.id, 'c2');
        expect(restored.prepItems.single.cityId, 'c2');
        expect(restored.events.single.cityId, 'c1');
        expect(formatTripMoney(150, currencyCode: 'USD'), '\$150');
        expect(formatTripMoney(150, currencyCode: 'INR'), '₹150');
      },
    );
  });

  group('320px @ 2.0x text scale layout smoke tests (zero overflow)', () {
    Future<void> pumpTiny(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            databaseProvider.overrideWithValue(db),
            travelServiceProvider.overrideWithValue(travel),
            bookingServiceProvider.overrideWithValue(bookingSvc),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: widget!,
            ),
            home: child,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('all core redesigned Travel screens fit 320px @ 2.0x cleanly', (
      tester,
    ) async {
      // Zero-trips interactive Apple-white studio.
      await pumpTiny(tester, const TravelHubScreen());
      expect(find.text('Where are you going?'), findsOneWidget);

      final tripId = await travel.createTrip(
        name: 'Winter getaway',
        start: DateTime(2026, 12, 18),
        end: DateTime(2026, 12, 19),
        budget: 15000,
      );
      await pumpTiny(tester, const TravelHubScreen());
      expect(find.text('Winter getaway'), findsWidgets);

      await pumpTiny(tester, const TripSetupFlowScreen());
      expect(find.text('Trip basics'), findsOneWidget);
      expect(find.text('Basics'), findsOneWidget);

      await pumpTiny(tester, TripCockpitScreen(id: tripId));
      expect(find.text('JOURNEY & BOOKINGS'), findsOneWidget);
      expect(find.text('Spend & Bills'), findsOneWidget);
      expect(find.text('IDs & Vault'), findsOneWidget);
      expect(find.text('Checklists'), findsOneWidget);
      expect(find.text('Plan & Stops'), findsOneWidget);

      await pumpTiny(tester, TripBookingsScreen(tripId: tripId));
      expect(find.text('ARRIVE'), findsOneWidget);

      await pumpTiny(tester, TripChecklistScreen(tripId: tripId));
      expect(find.text('Checklists'), findsOneWidget);

      await pumpTiny(tester, TripDocsScreen(tripId: tripId));
      expect(find.text('Documents'), findsOneWidget);

      await pumpTiny(tester, TripLocalPlanScreen(tripId: tripId));
      expect(find.text('LOCAL ARRIVAL RIDES'), findsOneWidget);

      await pumpTiny(tester, TripBillsScreen(tripId: tripId));
      expect(find.text('TOTAL SPENT'), findsOneWidget);

      await pumpTiny(tester, TripScanScreen(tripId: tripId));
      expect(find.text('Metro QR'), findsWidgets);

      await pumpTiny(tester, TripRecapScreen(tripId: tripId));
      expect(find.text('Highlights'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets(
      'multi-city lock snapshot & Day 1/2 headers fit 320px @ 2.0x cleanly',
      (tester) async {
        final tripId = await travel.createTrip(
          name: 'Multi-city loop',
          start: DateTime(2026, 12, 18),
          end: DateTime(2026, 12, 21),
          budget: 25000,
        );
        final store = TripItineraryStore(prefs);
        await store.save(
          TripItinerary(
            tripId: tripId,
            cityChapters: const [
              TripCityChapter(
                id: 'c_del',
                city: 'Delhi',
                status: TripCityStatus.done,
                locked: true,
              ),
              TripCityChapter(
                id: 'c_jpr',
                city: 'Jaipur',
                status: TripCityStatus.active,
              ),
            ],
            events: [
              TripEventItem(
                id: 'e1',
                title: 'Check-in Hotel',
                at: DateTime(2026, 12, 18, 10, 0),
                timed: true,
                cityId: 'c_del',
              ),
              TripEventItem(
                id: 'e2',
                title: 'Amber Fort',
                at: DateTime(2026, 12, 20, 9, 30),
                timed: true,
                cityId: 'c_jpr',
              ),
            ],
            prepItems: const [
              TripPrepItem(
                id: 'p1',
                title: 'Confirm train',
                cityId: 'c_del',
                done: true,
              ),
              TripPrepItem(id: 'p2', title: 'Book guide', cityId: 'c_jpr'),
            ],
          ),
        );

        await pumpTiny(tester, TripLocalPlanScreen(tripId: tripId));
        expect(find.text('Delhi'), findsOneWidget);
        expect(find.text('Jaipur'), findsOneWidget);
        expect(find.textContaining('DAY 3'), findsOneWidget);
        expect(find.text('Amber Fort'), findsOneWidget);

        // Tap completed Delhi chapter → read-only locked snapshot + Unlock.
        await tester.tap(find.text('Delhi'));
        await tester.pumpAndSettle();
        expect(find.text('Unlock'), findsOneWidget);
        expect(find.textContaining('DAY 1'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await pumpTiny(tester, TripChecklistScreen(tripId: tripId));
        expect(find.text('All trip'), findsOneWidget);
        expect(find.text('Delhi'), findsOneWidget);
        expect(find.text('Jaipur'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });
}
