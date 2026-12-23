import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/thought_wall/board/palace_card.dart';
import 'package:ascent/features/thought_wall/thought_wall_preferences.dart';
import 'package:ascent/shared/widgets/ascent_spotlight.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'AscentSpotlight matches PalaceCard asymmetric bubble contour when highlighted',
    (tester) async {
      final now = DateTime(2026, 12, 23, 10, 0);
      final thought = Thought(
        id: 42,
        content: 'Build simple routines that survive bad days.',
        category: 'wall',
        mood: 'thought',
        colorHex: '#000000',
        createdAt: now,
        isPinned: false,
        isArchived: false,
        isCompleted: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AscentTheme.dark(),
          home: Scaffold(
            body: PalaceCard(
              thought: thought,
              now: now,
              highlight: true,
              appearance: const ThoughtWallAppearance(
                style: ThoughtCardStyle.bubble,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final spotlight = tester.widget<AscentSpotlight>(
        find.byType(AscentSpotlight),
      );
      expect(
        spotlight.borderRadius,
        PalaceCard.shapeFor(ThoughtCardStyle.bubble, TextDirection.ltr),
      );

      final litFinder = find.byKey(const ValueKey('spotlight_lit'));
      expect(litFinder, findsOneWidget);
      final decorated = tester.widget<DecoratedBox>(litFinder);
      final dec = decorated.decoration as BoxDecoration;
      expect(
        dec.borderRadius,
        const BorderRadius.only(
          topLeft: Radius.circular(6),
          topRight: Radius.circular(22),
          bottomLeft: Radius.circular(22),
          bottomRight: Radius.circular(22),
        ),
      );

      await tester.pump(const Duration(seconds: 2));
    },
  );
}
