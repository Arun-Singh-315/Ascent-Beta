import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/trip_checklist_engine.dart';
import 'package:ascent/features/travel/redesign/travel_v4_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('computeTripReadiness aggregates bookings, docs, and Care doses', () {
    const summary = TripPendingSummary(
      items: [],
      beforeCount: 0,
      packOpenCount: 0,
      packingUnlocked: true,
      docsReady: 2,
      docsTotal: 2,
      bookingsDone: 2,
      bookingsTotal: 3,
    );
    final r = computeTripReadiness(
      summary: summary,
      doses: (1, 3),
      hasCareDoses: true,
    );
    expect(r.done, 5);
    expect(r.total, 8);
    expect(r.percent, 63);
    expect(r.gapLabel, 'Pack 2 med doses');

    final ready = computeTripReadiness(
      summary: const TripPendingSummary(
        items: [],
        beforeCount: 0,
        packOpenCount: 0,
        packingUnlocked: false,
        docsReady: 2,
        docsTotal: 2,
        bookingsDone: 2,
        bookingsTotal: 2,
      ),
      doses: (0, 0),
      hasCareDoses: false,
    );
    expect(ready.allReady, isTrue);
    expect(ready.percent, 100);
    expect(ready.gapLabel, isNull);
  });

  testWidgets('WalletFlipPass flips cleanly at 320px @ 2.0x in dark mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var flipped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AscentTheme.dark(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 680),
            textScaler: TextScaler.linear(2.0),
          ),
          child: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    const TripReadinessRing(ratio: 0.72),
                    const SizedBox(height: 12),
                    const LiveJourneyStrip(
                      status: LiveJourneyStatus(
                        label: 'En route · 62%',
                        detail: '48m left · Arr 4:25 pm',
                        progress: 0.62,
                        isLive: true,
                        icon: Icons.flight_takeoff,
                      ),
                    ),
                    const SizedBox(height: 12),
                    WalletFlipPass(
                      flipped: flipped,
                      front: ElevatedButton(
                        key: const ValueKey('front_btn'),
                        onPressed: () => setState(() => flipped = true),
                        child: const Text('Show QR pass'),
                      ),
                      back: WalletPassQrBack(
                        title: 'AI 204 · DEL → BLR',
                        subtitle: 'Flight · In 3h 12m',
                        qrPayload: 'FLIGHT | AI 204 | DEL->BLR | REF:ABC123',
                        refLabel: 'PNR',
                        refValue: 'ABC123',
                        metaChips: const [('Seat', '14A'), ('Coach', 'E')],
                        onCopyRef: () {},
                        onShareSafe: () {},
                        onFlipBack: () => setState(() => flipped = false),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text('72%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('front_btn')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text('BOARDING & PASS QR'), findsOneWidget);
    expect(find.text('Copy PNR'), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet_flip_back_btn')), findsOneWidget);
  });

  test('BookingKind import sanity', () {
    expect(BookingKind.flight.moves, isTrue);
  });
}
