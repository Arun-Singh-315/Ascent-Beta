import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/thought_wall/board/palace_card.dart';
import 'package:ascent/features/thought_wall/board/thought_lines.dart';
import 'package:ascent/features/thought_wall/thought_wall_preferences.dart';
import 'package:ascent/features/thought_wall/utils/market_price_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('MarketPriceHelper unit tests', () {
    test('parses rupee prices without confusing bare quantities', () {
      expect(MarketPriceHelper.parsePrice('Tomatoes · ₹60'), 60);
      expect(MarketPriceHelper.parsePrice('Milk - ₹55.50'), 55.5);
      expect(MarketPriceHelper.parsePrice('Onions ₹40'), 40);
      expect(MarketPriceHelper.parsePrice('₹120 Rice 2kg'), 120);
      expect(MarketPriceHelper.parsePrice('Bread Rs. 45'), 45);
      expect(MarketPriceHelper.parsePrice('Oil 1L · ₹1,250'), 1250);
      expect(MarketPriceHelper.parsePrice('Rice 2kg'), isNull);
      expect(MarketPriceHelper.parsePrice('Eggs 12'), isNull);
    });

    test('strips price token cleanly from item label', () {
      expect(MarketPriceHelper.stripPrice('Tomatoes · ₹60'), 'Tomatoes');
      expect(MarketPriceHelper.stripPrice('₹120 Rice 2kg'), 'Rice 2kg');
      expect(MarketPriceHelper.stripPrice('Bread Rs. 45'), 'Bread');
      expect(MarketPriceHelper.stripPrice('Eggs 12'), 'Eggs 12');
    });

    test(
      'updates, clears, and toggles item price preserving tick & highlight',
      () {
        const base = 'City market:\n☐ Tomatoes\n☑ ★ Milk · ₹55\n☐ Bread';
        final priced = MarketPriceHelper.setItemPrice(base, 0, 60);
        expect(
          priced,
          'City market:\n☐ Tomatoes · ₹60\n☑ ★ Milk · ₹55\n☐ Bread',
        );

        final cleared = MarketPriceHelper.setItemPrice(priced, 1, null);
        expect(cleared, 'City market:\n☐ Tomatoes · ₹60\n☑ ★ Milk\n☐ Bread');

        final doneAndPriced = MarketPriceHelper.setItemDoneAndPrice(
          cleared,
          2,
          done: true,
          price: 45,
        );
        expect(
          doneAndPriced,
          'City market:\n☐ Tomatoes · ₹60\n☑ ★ Milk\n☑ Bread · ₹45',
        );
      },
    );

    test('converts multi-line and comma-separated input into checkboxes', () {
      expect(
        MarketPriceHelper.convertToChecklist('Market:\nTomatoes\nMilk\nBread'),
        'Market:\n☐ Tomatoes\n☐ Milk\n☐ Bread',
      );
      expect(
        MarketPriceHelper.convertToChecklist('Market: Milk, Eggs, Bread'),
        'Market:\n☐ Milk\n☐ Eggs\n☐ Bread',
      );
      expect(MarketPriceHelper.looksConvertibleToList('Milk, Eggs'), isTrue);
      expect(MarketPriceHelper.looksConvertibleToList('Just a note'), isFalse);
    });

    test('summarizes bought count, open count, and totals accurately', () {
      const body =
          'City market:\n☐ Apples · ₹180\n☑ Tomatoes · ₹60\n☑ Milk · ₹55\n☐ Salt';
      final summary = MarketPriceHelper.summarize(parseThoughtLines(body));
      expect(summary.openCount, 2);
      expect(summary.boughtCount, 2);
      expect(summary.boughtPrice, 115);
      expect(summary.totalPrice, 295);
      expect(summary.hasPrices, isTrue);
    });
  });

  group('PalaceCard compact Market List widget tests', () {
    final now = DateTime(2027, 1, 2, 12, 0);

    Thought makeMarketThought(String content) => Thought(
      id: 42,
      content: content,
      category: 'general',
      mood: 'plain',
      colorHex: '#000000',
      createdAt: now,
      isPinned: false,
      isArchived: false,
      isCompleted: false,
    );

    const bigList =
        'City market:\n'
        '☐ Tomatoes\n'
        '☐ Onions 2kg\n'
        '☐ Potatoes\n'
        '☐ Coriander\n'
        '☐ Green chillies\n'
        '☐ Garlic\n'
        '☐ Ginger\n'
        '☐ Curd\n'
        '☐ Paneer\n'
        '☐ Lemons\n'
        '☐ Apples · ₹180\n'
        '☑ Milk · ₹55\n'
        '☑ Bread · ₹45\n'
        '☑ Eggs 12 · ₹90\n'
        '☑ Sugar 1kg · ₹48';

    testWidgets(
      'collapses bought items into one compact strip and expands with strike-through',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AscentTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: PalaceCard(
                  thought: makeMarketThought(bigList),
                  now: now,
                  appearance: const ThoughtWallAppearance(),
                  onToggleItem: (_) {},
                  onPriceTap: (_, _, _, _) {},
                  onQuickAddItem: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Compact bought strip is collapsed by default.
        expect(find.text('Bought 4 · ₹238'), findsOneWidget);
        expect(find.text('Milk'), findsNothing);
        expect(find.text('₹238 / ₹418'), findsOneWidget);
        expect(find.text('4/15'), findsOneWidget);
        expect(find.text('+1 more item'), findsOneWidget);

        // Expand bought strip -> struck-through bought items appear cleanly inside same card.
        await tester.tap(find.byKey(const ValueKey('market_bought_toggle_42')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Milk'), findsOneWidget);
        expect(find.text('₹55'), findsOneWidget);

        final milkRich = tester.widget<Text>(find.text('Milk'));
        expect(
          milkRich.textSpan?.style?.decoration,
          TextDecoration.lineThrough,
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final dark in [false, true]) {
      testWidgets(
        'big 15-item market list fits 320 px at 2.0x text (${dark ? 'dark' : 'light'})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? AscentTheme.dark() : AscentTheme.light(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: PalaceCard(
                    thought: makeMarketThought(bigList),
                    now: now,
                    appearance: const ThoughtWallAppearance(),
                    onToggleItem: (_) {},
                    onPriceTap: (_, _, _, _) {},
                    onQuickAddItem: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          // Expand bought section too and verify zero overflow at 320px @ 2.0x.
          await tester.tap(
            find.byKey(const ValueKey('market_bought_toggle_42')),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
