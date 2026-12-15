import 'package:ascent/features/home/widgets/home_feed_entrance.dart';
import 'package:ascent/features/home/widgets/home_scroll_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _opacityOf(WidgetTester t, String text) => t
    .widget<Opacity>(
      find.ancestor(of: find.text(text), matching: find.byType(Opacity)).first,
    )
    .opacity;

void main() {
  test(
    'the header settles over 120 px, the bar waits for the top card to go',
    () {
      expect(HomeScrollMotion.cardScale(0), 1);
      expect(HomeScrollMotion.cardScale(120), closeTo(.96, 1e-9));
      expect(HomeScrollMotion.cardScale(900), closeTo(.96, 1e-9));
      expect(HomeScrollMotion.cardScale(-900), closeTo(1.03, 1e-9));
      expect(HomeScrollMotion.greetingOpacity(0), 1);
      expect(HomeScrollMotion.greetingOpacity(120), 0);
      expect(HomeScrollMotion.greetingLag(900), 16);
      double bar(double y) => HomeScrollMotion.barOpacity(y, headerHeight: 500);
      expect(bar(380), 0);
      expect(bar(404), .5);
      expect(bar(428), 1);
    },
  );

  testWidgets('reduce motion keeps the greeting fade and drops movement', (
    t,
  ) async {
    final y = ValueNotifier<double>(60);
    addTearDown(y.dispose);
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              HomeGreetingMotion(offset: y, child: const Text('Hello')),
              HomeTopCardMotion(offset: y, child: const Text('Card')),
            ],
          ),
        ),
      ),
    );
    expect(_opacityOf(t, 'Hello'), .5);
    final before = t.getTopLeft(find.text('Card'));
    y.value = 120;
    await t.pump();
    expect(t.getTopLeft(find.text('Card')), before);
    expect(_opacityOf(t, 'Hello'), 0);
  });

  group('sections arrive', () {
    Widget feed(ScrollController c, {bool still = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: ListView(
          controller: c,
          children: [
            for (var i = 0; i < 8; i++)
              HomeFeedEntrance(
                index: i,
                child: SizedBox(height: 400, child: Text('s$i')),
              ),
          ],
        ),
      ),
    );

    setUp(HomeFeedEntrance.reset);

    testWidgets('only when they come on screen, and once', (t) async {
      final c = ScrollController();
      addTearDown(c.dispose);
      await t.pumpWidget(feed(c));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 400));
      expect(_opacityOf(t, 's0'), 1);
      // Built ahead, just below the 600 px view, so still waiting.
      expect(
        t
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.text('s2', skipOffstage: false),
                    matching: find.byType(Opacity, skipOffstage: false),
                  )
                  .first,
            )
            .opacity,
        0,
      );
      c.jumpTo(500);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(_opacityOf(t, 's2'), inExclusiveRange(0, 1));
      await t.pump(const Duration(milliseconds: 300));
      expect(_opacityOf(t, 's2'), 1);

      // Leaving and coming back never replays it.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(feed(c));
      expect(_opacityOf(t, 's0'), 1);
    });

    testWidgets('at once with reduce motion, and from the seventh on', (
      t,
    ) async {
      final c = ScrollController();
      addTearDown(c.dispose);
      await t.pumpWidget(feed(c, still: true));
      expect(_opacityOf(t, 's0'), 1);
      HomeFeedEntrance.reset();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(feed(c));
      c.jumpTo(2600);
      await t.pump();
      expect(_opacityOf(t, 's7'), 1);
      await t.pump(const Duration(seconds: 1));
    });
  });
}
