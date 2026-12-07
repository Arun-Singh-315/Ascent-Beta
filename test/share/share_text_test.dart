import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/thought_wall/board/thought_space_screen.dart';
import 'package:ascent/features/travel/place_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime(2026, 12, 7, 18, 30);

  test('a place shares its name, area, time, note and a map link', () {
    final text = placeShareText(
      VisitRow(
        id: 'v1',
        name: 'Baga Beach',
        area: 'Goa',
        lat: 15.5553,
        lon: 73.7517,
        at: at,
        note: 'Best sunset',
        named: true,
        settled: true,
        createdAt: at,
        updatedAt: at,
      ),
    );
    expect(text, '''📍 Baga Beach
Goa
Mon 7 Dec 2026, 6:30 PM

Best sunset

https://maps.google.com/?q=15.555300,73.751700''');
  });

  test('a space shares open entries first, done ones ticked', () {
    Thought th(int id, String c, {bool done = false}) => Thought(
      id: id,
      content: c,
      category: 'custom_x',
      isCompleted: done,
      isPinned: false,
      isArchived: false,
      createdAt: at.add(Duration(minutes: id)),
      mood: 'thought',
      colorHex: '',
    );
    expect(
      spaceShareText('Groceries', [
        th(1, 'Milk', done: true),
        th(2, 'Oats'),
        th(3, 'Eggs'),
      ]),
      'Groceries\n\n• Oats\n• Eggs\n✓ Milk',
    );
  });
}
