import 'package:ascent/core/notifications/notification_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  DateTime at(int h, [int m = 0, int d = 15]) => DateTime(2026, 12, d, h, m);

  test('quiet hours run over midnight, and can be off', () {
    const q = QuietHours();
    expect(q.covers(at(22, 29)), isFalse);
    expect(q.covers(at(22, 30)), isTrue);
    expect(q.covers(at(3)), isTrue);
    expect(q.covers(at(7)), isFalse);
    expect(q.copyWith(on: false).covers(at(3)), isFalse);
    expect(const QuietHours(from: 60, to: 300).covers(at(3)), isTrue);
    expect(const QuietHours(from: 60, to: 300).covers(at(23)), isFalse);
  });

  test('things due within ten minutes are one moment', () {
    expect(
      byMoment([at(9, 30), at(9), at(9, 10), at(9, 11)], (t) => t),
      [
        [at(9), at(9, 10)],
        [at(9, 11)],
        [at(9, 30)],
      ].expand((g) => g.length == 1 && g.single == at(9, 30) ? [g] : [g]),
    );
  });

  group('eight a day', () {
    late SharedPreferences prefs;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });
    NotifyBudget budget(DateTime now) => NotifyBudget(prefs, now);

    test('the earliest fit, each day on its own', () {
      final b = budget(at(6));
      final fit = b.fit('plans', [
        for (var h = 8; h < 20; h++) at(h),
        at(9, 0, 16),
      ], (t) => t);
      expect(fit.where((t) => t.day == 15), [
        for (var h = 8; h < 16; h++) at(h),
      ]);
      expect(fit.last, at(9, 0, 16));
    });

    test('plans go before water; water takes what is left', () async {
      final b = budget(at(6));
      await b.plan('water', [for (var h = 8; h < 16; h++) at(h)]);
      expect(b.left('plans', at(0)), 8);
      await b.plan('brief', [at(8), at(20, 30)]);
      await b.plan('plans', [at(9), at(10), at(11)]);
      expect(b.left('water', at(0)), 3);
      expect(b.left('water', at(0, 0, 16)), 8);
    });

    test('what already came stays counted through a resync', () async {
      await budget(at(6)).plan('water', [at(8), at(10), at(12)]);
      final later = budget(at(10, 30));
      expect(later.sent('water'), [at(8), at(10)]);
      await later.plan('water', const []);
      expect(later.sent('water'), [at(8), at(10)]);
      expect(later.left('water', at(0)), 6);
      // Even plans can't go over once water has come.
      expect(later.left('plans', at(0)), 6);
      // A new day starts again.
      expect(budget(at(6, 0, 16)).left('water', at(0, 0, 16)), 8);
    });
  });
}
