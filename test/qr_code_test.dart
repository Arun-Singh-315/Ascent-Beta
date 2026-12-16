import 'dart:convert';

import 'package:ascent/core/utils/qr_code.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reads a code back the way a phone does: format bits, unmask, walk the
/// columns, undo the blocks. Written apart from the encoder on purpose.
String read(QrCode q) {
  final n = q.size, v = (n - 17) ~/ 4;
  bool d(int x, int y) => q.at(x, y);
  var format = 0;
  final spots = [
    for (var i = 0; i < 6; i++) (8, i),
    (8, 7),
    (8, 8),
    (7, 8),
    for (var x = 5; x >= 0; x--) (x, 8),
  ];
  for (final (i, (x, y)) in spots.indexed) {
    if (d(x, y)) format |= 1 << i;
  }
  final plain = format ^ 0x5412;
  expect(plain >> 13, 0, reason: 'correction level M');
  final mask = plain >> 10 & 7;
  // Both copies of the format agree.
  var copy = 0;
  for (var i = 0; i < 8; i++) {
    if (d(n - 1 - i, 8)) copy |= 1 << i;
  }
  for (var i = 8; i < 15; i++) {
    if (d(8, n - 15 + i)) copy |= 1 << i;
  }
  expect(copy, format);
  const centres = {
    1: <int>[],
    2: [6, 18],
    3: [6, 22],
    4: [6, 26],
    5: [6, 30],
    6: [6, 34],
    7: [6, 22, 38],
    8: [6, 24, 42],
    9: [6, 26, 46],
    10: [6, 28, 50],
  };
  bool kept(int x, int y) {
    if (x == 6 || y == 6) return true;
    if (x < 9 && y < 9 || x < 9 && y >= n - 8 || x >= n - 8 && y < 9) {
      return true;
    }
    if (v >= 7 && (x < 6 && y >= n - 11 || y < 6 && x >= n - 11)) return true;
    final c = centres[v]!;
    for (final a in c) {
      for (final b in c) {
        final corner =
            a == 6 && b == 6 || a == 6 && b == c.last || a == c.last && b == 6;
        if (!corner && (x - a).abs() <= 2 && (y - b).abs() <= 2) return true;
      }
    }
    return false;
  }

  bool flip(int x, int y) => [
    (x + y) % 2 == 0,
    y % 2 == 0,
    x % 3 == 0,
    (x + y) % 3 == 0,
    (y ~/ 2 + x ~/ 3) % 2 == 0,
    (x * y) % 2 + (x * y) % 3 == 0,
    ((x * y) % 2 + (x * y) % 3) % 2 == 0,
    ((x + y) % 2 + (x * y) % 3) % 2 == 0,
  ][mask];
  final bits = <bool>[];
  var up = true;
  for (var x = n - 1; x > 0; x -= 2) {
    if (x == 6) x--;
    for (var k = 0; k < n; k++) {
      final y = up ? n - 1 - k : k;
      for (final cx in [x, x - 1]) {
        if (!kept(cx, y)) bits.add(d(cx, y) != flip(cx, y));
      }
    }
    up = !up;
  }
  final words = [
    for (var i = 0; i + 8 <= bits.length; i += 8)
      bits.sublist(i, i + 8).fold(0, (a, b) => a << 1 | (b ? 1 : 0)),
  ];
  // Data bytes in each block at level M, from the standard's table 9.
  const blocks = {
    1: [16],
    2: [28],
    3: [44],
    4: [32, 32],
    5: [43, 43],
    6: [27, 27, 27, 27],
    7: [31, 31, 31, 31],
    8: [38, 38, 39, 39],
    9: [36, 36, 36, 37, 37],
    10: [43, 43, 43, 43, 44],
  };
  final sizes = blocks[v]!;
  final out = [for (final _ in sizes) <int>[]];
  var at = 0;
  for (var i = 0; i < sizes.last; i++) {
    for (final (b, size) in sizes.indexed) {
      if (i < size) out[b].add(words[at++]);
    }
  }
  final data = [for (final b in out) ...b];
  final stream = [
    for (final b in data)
      for (var i = 7; i >= 0; i--) b >> i & 1,
  ];
  int take(int from, int len) =>
      stream.sublist(from, from + len).fold(0, (a, b) => a << 1 | b);
  expect(take(0, 4), 4, reason: 'byte mode');
  final count = v < 10 ? 8 : 16;
  final len = take(4, count);
  return utf8.decode([
    for (var i = 0; i < len; i++) take(4 + count + i * 8, 8),
  ]);
}

void main() {
  test('correction bytes match the published example', () {
    // "HELLO WORLD", version 1-M.
    expect(
      QrCode.correction([
        32, 91, 11, 120, 209, 114, 220, 77, //
        67, 64, 236, 17, 236, 17, 236, 17,
      ], 10),
      [196, 35, 39, 119, 235, 215, 231, 226, 93, 23],
    );
  });

  test('format bits match the standard’s table for level M', () {
    expect(
      [for (var m = 0; m < 8; m++) QrCode.formatBits(m).toRadixString(2)],
      [
        '101010000010010',
        '101000100100101',
        '101111001111100',
        '101101101001011',
        '100010111111001',
        '100000011001110',
        '100111110010111',
        '100101010100000',
      ],
    );
  });

  test('every size reads back the same', () {
    for (final n in [1, 14, 15, 40, 60, 84, 100, 122, 150, 180, 213]) {
      final text = List.generate(
        n,
        (i) => String.fromCharCode(33 + (i * 7 + n) % 90),
      ).join();
      final q = QrCode.of(text)!;
      expect(read(q), text, reason: '$n characters');
    }
    expect(read(QrCode.of('अमरकंटक ₹700')!), 'अमरकंटक ₹700');
    expect(QrCode.of('x' * 214), isNull);
  });
}
