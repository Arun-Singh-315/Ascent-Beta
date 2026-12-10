import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ascent/core/providers/appearance_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/services/haptics.dart';
import 'package:flutter/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> container(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('choices persist and reset brings back the standard look', () async {
    var c = await container({});
    expect(c.read(appearanceProvider).isDefault, isTrue);
    await c
        .read(appearanceProvider.notifier)
        .update(
          (a) => a.copyWith(
            textSize: TextSizeChoice.large,
            density: HomeDensity.compact,
            startScreen: StartScreen.mind,
          ),
        );
    final saved = c
        .read(sharedPreferencesProvider)
        .getString(appearancePreferenceKey)!;
    c = await container({appearancePreferenceKey: saved});
    final look = c.read(appearanceProvider);
    expect(look.textSize, TextSizeChoice.large);
    expect(look.density, HomeDensity.compact);
    expect(look.startScreen.route, '/thought-wall');
    await c.read(appearanceProvider.notifier).reset();
    expect(c.read(appearanceProvider).isDefault, isTrue);
  });

  test('unknown or broken values fall back one by one', () async {
    final c = await container({
      appearancePreferenceKey: '{"motion":"still","haptics":"buzz"}',
    });
    final look = c.read(appearanceProvider);
    expect(look.motion, MotionChoice.still);
    expect(look.haptics, HapticsChoice.full);
    final broken = await container({appearancePreferenceKey: 'nope'});
    expect(broken.read(appearanceProvider).isDefault, isTrue);
  });

  test('haptics follow the choice: off is silent, subtle is a tick', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String);
          }
          return null;
        });
    addTearDown(() => AscentHaptics.choice = HapticsChoice.full);

    AscentHaptics.choice = HapticsChoice.off;
    await AscentHaptics.mediumImpact();
    await AscentHaptics.selectionClick();
    expect(calls, isEmpty);

    AscentHaptics.choice = HapticsChoice.subtle;
    await AscentHaptics.mediumImpact();
    expect(calls, ['HapticFeedbackType.selectionClick']);

    AscentHaptics.choice = HapticsChoice.full;
    await AscentHaptics.mediumImpact();
    expect(calls.last, 'HapticFeedbackType.mediumImpact');
  });
}
