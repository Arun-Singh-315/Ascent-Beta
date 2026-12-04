import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ascent/shared/widgets/app_text_field.dart';
import 'package:ascent/shared/widgets/section_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sand & Ember Palette & Tokens', () {

  });

  group('Global Input Rule - AppTextField', () {
    testWidgets(
      'AppTextField renders single enclosure without nested borders',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppTextField(
                hintText: 'What should we call you?',
                prefixIcon: const Icon(AppIcons.personOutline),
              ),
            ),
          ),
        );

        expect(find.byType(TextField), findsOneWidget);
        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.decoration?.filled, isTrue);
        // No fill: the field takes the colour of what it sits on.
        expect(textField.decoration?.fillColor, Colors.transparent);
        expect(
          (textField.decoration?.enabledBorder as OutlineInputBorder?)
              ?.borderSide
              .width,
          1.0,
        );
        expect(textField.decoration?.prefixIcon, isNotNull);
        expect(textField.decoration?.hintText, 'What should we call you?');
      },
    );
  });

  group('Glowing Ask Jarvis Card on Home', () {
  });

  group('Things / Plans Soft Actions', () {
  });

  group('SectionCard Consistency', () {
    testWidgets('Header row has icon + title on left, chevron on right', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SectionCard(
              title: 'Mindspace',
              icon: AppIcons.lightbulbOutline,
              onOpen: () {},
              child: const Text('Mindspace content'),
            ),
          ),
        ),
      );

      expect(find.text('Mindspace'), findsOneWidget);
      expect(find.byIcon(AppIcons.lightbulbOutline), findsOneWidget);
      expect(find.byIcon(AppIcons.chevronRight), findsOneWidget);
    });
  });

  group('Accessibility & Small Screen Safety (320px width & 2.0x scale)', () {

  });
}
