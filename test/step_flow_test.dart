import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/app/theme/ascent_tokens.dart';
import 'package:ascent/shared/widgets/ascent_small_button.dart';
import 'package:ascent/shared/widgets/step_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Flow extends StatefulWidget {
  const _Flow({required this.onDone});
  final VoidCallback onDone;
  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> {
  String name = '';
  @override
  Widget build(BuildContext context) => StepFlow(
    title: 'New trip',
    finishLabel: 'Start trip',
    onFinish: widget.onDone,
    steps: [
      FlowStep(
        title: 'Where to?',
        canContinue: name.trim().isNotEmpty,
        builder: (_) => TextField(
          key: const ValueKey('name'),
          onChanged: (v) => setState(() => name = v),
        ),
      ),
      FlowStep(title: 'Who’s coming?', builder: (_) => const Text('people')),
    ],
  );
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('Back/Next walk the steps; Next waits for an answer '
        '(${dark ? 'dark' : 'light'}, 320 px, 2x text)', (t) async {
      var done = false;
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(2)),
            child: w!,
          ),
          home: Scaffold(body: _Flow(onDone: () => done = true)),
        ),
      );
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('step_flow_next')));
      await t.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget, reason: 'disabled');
      await t.enterText(find.byKey(const ValueKey('name')), 'Goa');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('step_flow_next')));
      await t.pumpAndSettle();
      expect(find.text('Step 2 of 2'), findsOneWidget);
      expect(find.text('Start trip'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('step_flow_back')));
      await t.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('step_flow_next')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('step_flow_next')));
      await t.pumpAndSettle();
      expect(done, isTrue);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('outline small button: transparent pill with a clear edge', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Scaffold(
          body: AscentSmallButton.ghost(label: 'All', onPressed: () {}),
        ),
      ),
    );
    final box = t.widget<Container>(
      find.descendant(
        of: find.byType(AscentSmallButton),
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.decoration is BoxDecoration,
        ),
      ),
    );
    final deco = box.decoration! as BoxDecoration;
    expect(deco.color, Colors.transparent);
    expect(
      (deco.border! as Border).top.color,
      AscentTokens.light.action.withValues(alpha: .45),
    );
  });
}
