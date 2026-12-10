import 'package:ascent/app/theme/calm_blue_palette.dart';
import 'package:ascent/app/theme/shared_control_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pillar tints lift to readable colours in dark mode', () {
    expect(PillarTints.adapt(PillarTints.plan, dark: false), PillarTints.plan);
    expect(
      PillarTints.adapt(PillarTints.plan, dark: true),
      CalmBluePalette.darkAction,
    );
    expect(
      PillarTints.adapt(PillarTints.water, dark: true),
      PillarTints.waterDark,
    );
    expect(
      PillarTints.adapt(PillarTints.promise, dark: true),
      PillarTints.promiseDark,
    );
  });
}
