import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/services/voice_input.dart';
import 'package:ascent/shared/widgets/voice_mic_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeVoice implements VoiceInput {
  void Function(String)? onText;
  void Function()? onDone;
  bool stopped = false;

  @override
  Future<bool> start({
    required void Function(String words) onText,
    required void Function() onDone,
  }) async {
    this.onText = onText;
    this.onDone = onDone;
    return true;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    onDone?.call();
  }
}

void main() {
  testWidgets('VoiceMicButton appends dictated words and stops cleanly', (
    tester,
  ) async {
    final fake = _FakeVoice();
    final ctrl = TextEditingController(text: 'Buy');
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [voiceInputProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: Scaffold(body: VoiceMicButton(controller: ctrl)),
        ),
      ),
    );

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    fake.onText?.call('milk and bread');
    await tester.pump();

    expect(ctrl.text, 'Buy milk and bread');

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(fake.stopped, isTrue);
  });
}
