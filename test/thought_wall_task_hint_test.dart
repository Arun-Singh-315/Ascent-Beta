import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/features/thought_wall/utils/task_hint.dart';

void main() {
  final now = DateTime(2026, 12, 6, 10);

  test('task-like thoughts are spotted', () {
    for (final text in [
      'Call mom at 6',
      'pay rent tomorrow',
      'Dentist at 4pm',
      'Book tickets',
      'Email the landlord!',
    ]) {
      expect(looksLikeTask(text, now: now), isTrue, reason: text);
    }
  });

  test('reflections, lists and long notes are left alone', () {
    for (final text in [
      'All good today',
      'hiii 🙂',
      'What makes a good morning?',
      'Milk\nEggs\nBread',
      'A' * 81,
      '',
    ]) {
      expect(looksLikeTask(text, now: now), isFalse, reason: text);
    }
  });
}
