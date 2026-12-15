import 'dart:convert';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/entry/smart_draft.dart';
import 'package:ascent/core/medicine/medicine_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

Medicine med(
  String name, {
  String dose = '1 tablet',
  List<String> times = const ['08:00'],
  DateTime? start,
  int days = 5,
  int every = 1,
  String instructions = 'After food',
  bool active = true,
}) => Medicine(
  id: name.hashCode,
  name: name,
  purpose: '',
  dosage: dose,
  scheduledTimes: jsonEncode(times),
  durationDays: days,
  startDate: start ?? DateTime(2026, 11, 1),
  instructions: instructions,
  type: 'tablet',
  isActive: active,
  unitsPerDose: 1,
  system: 'allopathy',
  everyDays: every,
  createdAt: DateTime(2026, 11, 1),
);

void main() {
  test('one line fills everything, times from the routine', () {
    final e = medicineEntry('Dolo 650 twice a day after food for 5 days');
    expect((e.name, e.dose), ('Dolo 650', '650 mg tablet'));
    expect(e.times, ['08:30', '21:30']);
    expect((e.days, e.everyDays, e.instructions), (5, 1, 'After food'));
    expect(e.from, EntrySource.catalog);
  });

  test('times said in words, on the clock or as 1-0-1', () {
    List<String> times(String s) => medicineEntry(s).times;
    expect(times('Crocin after breakfast for 3 days'), ['08:30']);
    expect(times('Crocin after lunch and dinner'), ['14:00', '21:30']);
    expect(times('Crocin at 7 pm and 8:15 am'), ['08:15', '19:00']);
    expect(times('Tab. Crocin 1-0-1 x 5 days'), ['08:30', '21:30']);
    expect(times('Crocin 1-1-1'), ['08:30', '14:00', '21:30']);
    expect(medicineEntry('Crocin after lunch').food, FoodTiming.after);
  });

  test('a weekly medicine stays weekly unless they say daily', () {
    final e = medicineEntry('vitamin d3 after breakfast for 30 days');
    expect((e.everyDays, e.days), (7, 30));
    expect(e.times, ['08:30']);
    expect(medicineEntry('vitamin d3 daily').everyDays, 1);
    expect(medicineEntry('vitamin d3 at night daily').everyDays, 1);
  });

  test(
    'what they did last time beats the catalog; what they say beats both',
    () {
      final history = [
        med('Dolo 650', dose: 'Half a tablet', times: ['07:15'], days: 3),
        med('Iron', times: ['07:15', '22:00']),
      ];
      final again = medicineEntry('dolo 650', history: history);
      expect((again.dose, again.days), ('Half a tablet', 3));
      expect(again.times, ['07:15']);
      expect(again.from, EntrySource.history);
      final said = medicineEntry(
        'dolo 650 at night for 7 days',
        history: history,
      );
      expect((said.dose, said.days), ('Half a tablet', 7));
      expect(said.times, ['22:00']);
      // Their own morning is everyone's morning now.
      expect(medicineEntry('Crocin every morning', history: history).times, [
        '07:15',
      ]);
    },
  );

  test('a pasted list: one each, bullets and "Tab." dropped', () {
    final all = medicineEntries(
      '1. Tab. Zifi 200 mg 1-0-1\n\n- Cetirizine at night\n2) Cap Foobar 1-0-0',
    );
    expect(all.map((e) => e.name), ['Cefixime', 'Cetirizine', 'Foobar']);
    expect(all.last.form, 'capsule');
  });

  test('a photo: only the lines that are medicines', () {
    expect(
      medicineLinesIn(
        'Dr. Asha Rao, MBBS\nDate: 12/12/2026\nRx\nTab. Dolo 650 1-0-1 x 5 days\n'
        'Pantocid 40 mg before breakfast\nFoobarin 250 mg\nReview after 5 days\n'
        'Ph: 98765 43210',
      ),
      [
        'Tab. Dolo 650 1-0-1 x 5 days',
        'Pantocid 40 mg before breakfast',
        'Foobarin 250 mg',
      ],
    );
    expect(medicineLinesIn(''), isEmpty);
  });

  test('taken before: finished courses, newest first, each once', () {
    final now = DateTime(2026, 12, 15);
    final r = repeatable([
      med('Dolo 650', start: DateTime(2026, 10, 1)),
      med('Dolo 650', start: DateTime(2026, 11, 20)),
      med('Iron', start: DateTime(2026, 12, 1), days: 90),
      med('Zinc', start: DateTime(2026, 12, 1), active: false),
    ], now);
    expect(r.map((m) => m.name), ['Zinc', 'Dolo 650']);
  });

  test('suggestions: theirs first, no name twice', () {
    final s = suggestMedicines('dol', [med('Dolo 650')]);
    expect(s.mine.single.name, 'Dolo 650');
    expect(s.known.map((k) => k.name), isNot(contains('Dolo 650')));
    expect(suggestMedicines('d', [med('Dolo 650')]).mine, isEmpty);
  });

  test('editing keeps every word as it was', () {
    final m = med(
      'Old',
      dose: 'Recorded dose',
      times: ['07:15', '23:05'],
      instructions: 'Recorded instructions',
    );
    final e = MedicineEntry.fromMedicine(m);
    expect(e.dose, 'Recorded dose');
    expect(e.times, ['07:15', '23:05']);
    expect(e.instructions, 'Recorded instructions');
    final food = MedicineEntry.fromMedicine(
      med('x', instructions: 'After food · with milk'),
    );
    expect((food.food, food.note), (FoodTiming.after, 'with milk'));
    expect(food.instructions, 'After food · with milk');
  });

  test('a new form changes the dose with it', () {
    final e = medicineEntry('Dolo 650').withForm('syrup');
    expect((e.form, e.dose), ('syrup', '650 mg syrup · 10 ml'));
    final h = medicineEntry('Arnica 30C').withForm('dilution');
    expect(h.dose, '30C dilution · 5 drops in water');
    expect(medicineEntry('Foobar').withForm('syrup').dose, 'Syrup · 10 ml');
    expect(
      medicineEntry('Foobar').withForm('syrup').withForm('tablet').dose,
      '1 tablet',
    );
    final own = medicineEntry('Foobar').copyWith(dose: 'As prescribed');
    expect(own.withForm('capsule').dose, 'As prescribed');
  });

  test('an unknown medicine: once a day for a week, nothing claimed', () {
    final e = medicineEntry('Foobarin');
    expect((e.name, e.dose, e.days), ('Foobarin', '1 tablet', 7));
    expect(e.times, ['08:30']);
    expect(e.instructions, '');
  });

  test('picking a suggestion keeps what was said after the name', () {
    expect(pickedLine('vit', 'Vitamin D3'), 'Vitamin D3');
    expect(
      pickedLine('telma twice a day', 'Telmisartan', aliases: ['telma']),
      'Telmisartan twice a day',
    );
    expect(pickedLine('dolo 650 5 days', 'Dolo 650'), 'Dolo 650 5 days');
  });
}
