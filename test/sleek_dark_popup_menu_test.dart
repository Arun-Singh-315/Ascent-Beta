import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/shared/widgets/ascent_popup_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Sleek Dark Obsidian Popup Menu Theme', () {});

  group('AscentPopupMenuButton Widget', () {
    testWidgets(
      'renders AscentPopupMenuButton and exposes child icons in crisp contrasting theme',
      (tester) async {
        String? selectedVal;

        await tester.pumpWidget(
          MaterialApp(
            theme: AscentTheme.light(),
            home: Scaffold(
              body: Center(
                child: AscentPopupMenuButton<String>(
                  icon: const Icon(AppIcons.moreHoriz),
                  onSelected: (val) => selectedVal = val,
                  itemBuilder: (context) => [
                    ascentPopupItem(
                      value: 'edit',
                      icon: AppIcons.edit,
                      label: 'Edit thought',
                    ),
                    ascentPopupItem(
                      value: 'copy',
                      icon: AppIcons.copy,
                      label: 'Copy text',
                    ),
                    ascentPopupDestructiveItem(
                      value: 'delete',
                      icon: AppIcons.deleteOutline,
                      label: 'Delete thought',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Verify button is rendered
        expect(find.byType(AscentPopupMenuButton<String>), findsOneWidget);

        // Tap button to open popup
        await tester.tap(find.byType(AscentPopupMenuButton<String>));
        await tester.pumpAndSettle();

        // Verify menu items are present
        expect(find.text('Edit thought'), findsOneWidget);
        expect(find.text('Copy text'), findsOneWidget);
        expect(find.text('Delete thought'), findsOneWidget);

        // Verify icon presence
        expect(find.byIcon(AppIcons.edit), findsOneWidget);
        expect(find.byIcon(AppIcons.copy), findsOneWidget);
        expect(find.byIcon(AppIcons.deleteOutline), findsOneWidget);

        // Tap an item and verify callback fires
        await tester.tap(find.text('Edit thought'));
        await tester.pumpAndSettle();

        expect(selectedVal, equals('edit'));
      },
    );

    testWidgets(
      'AscentPopupMenuButton handles 320px width and 2.0x text scale without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320 * 2.0, 640 * 2.0);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AscentTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: Center(
                  child: AscentPopupMenuButton<String>(
                    icon: const Icon(AppIcons.moreHoriz),
                    itemBuilder: (context) => [
                      ascentPopupItem(
                        value: 'item1',
                        icon: AppIcons.folder,
                        label: 'Move to category with very long label',
                      ),
                      ascentPopupDestructiveItem(
                        value: 'delete',
                        icon: AppIcons.deleteOutline,
                        label: 'Delete thought immediately',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(AscentPopupMenuButton<String>));
        await tester.pumpAndSettle();

        // No RenderFlex overflow
        expect(tester.takeException(), isNull);
      },
    );
  });
}
