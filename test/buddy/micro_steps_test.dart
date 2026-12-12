import 'package:ascent/core/buddy/micro_steps.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads tick lines with lengths and keeps other notes', () {
    const notes =
        'Leg day\n☐ Warm-up · 5 min\n☑ Squats · 15 min\n[ ] Stretch\nBring towel';
    final s = microSteps(notes);
    expect(s, const [
      MicroStep('Warm-up', minutes: 5),
      MicroStep('Squats', minutes: 15, done: true),
      MicroStep('Stretch'),
    ]);
    expect(microTotal(s), 20);
    expect(currentMicro(s), 0);
    final next = withMicroSteps(notes, [
      s[0].copyWith(done: true),
      s[1],
      const MicroStep('Core', minutes: 10),
    ]);
    expect(
      next,
      'Leg day\n☑ Warm-up · 5 min\n☑ Squats · 15 min\n☐ Core · 10 min\nBring towel',
    );
    expect(currentMicro(microSteps(next)), 2);
  });

  test('empty, none and all done', () {
    expect(microSteps(null), isEmpty);
    expect(microSteps('just text'), isEmpty);
    expect(microTotal(const []), isNull);
    expect(currentMicro(const [MicroStep('a', done: true)]), isNull);
    expect(withMicroSteps(null, const [MicroStep('a')]), '☐ a');
    expect(withMicroSteps('☐ a\n☐ b', const []), '');
  });

  test('break it down fits the step’s length', () {
    final gym = breakDown('Gym', minutes: 60);
    expect(gym.first.text, 'Warm-up');
    expect(microTotal(gym), 60);
    expect(gym.every((s) => s.minutes! % 5 == 0 || s == gym.first), isTrue);

    final dsa = breakDown('DSA practice', minutes: 90);
    expect(dsa.map((s) => s.text), contains('Solve one medium'));
    expect(microTotal(dsa), 90);

    // Short steps keep only the biggest parts.
    final quick = breakDown('Clean room', minutes: 10);
    expect(quick.length, 2);
    expect(microTotal(quick), 10);

    // Anything else: get ready, do it, wrap up; 30 min when unknown.
    final other = breakDown('Fix the bike');
    expect(other.map((s) => s.text), ['Get ready', 'Do it', 'Wrap up']);
    expect(microTotal(other), 30);
  });

  test('every length adds up, from 5 minutes to 4 hours', () {
    for (final title in ['Gym', 'Study maths', 'Pack for Goa', 'Read', 'x']) {
      for (var m = 5; m <= 240; m += 5) {
        final s = breakDown(title, minutes: m);
        expect(microTotal(s), m, reason: '$title $m');
        expect(s.every((x) => x.minutes! > 0), isTrue, reason: '$title $m');
      }
    }
  });
}
