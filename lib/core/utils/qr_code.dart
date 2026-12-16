import 'dart:convert';
import 'dart:typed_data';

/// A QR code for [text], as rows of dark squares: byte mode, error
/// correction M, the smallest of versions 1 to 10 that holds it. Enough for
/// a link or a UPI payment (213 bytes). Follows ISO/IEC 18004.
class QrCode {
  QrCode._(this.size)
    : _on = List.generate(size, (_) => List.filled(size, false)),
      _fixed = List.generate(size, (_) => List.filled(size, false));

  /// Squares along a side, without the white border around it.
  final int size;
  final List<List<bool>> _on, _fixed;

  bool at(int x, int y) => _on[y][x];

  static const _ecPerBlock = [10, 16, 26, 18, 24, 16, 18, 22, 22, 26];
  static const _blocks = [1, 1, 1, 2, 2, 4, 4, 4, 5, 5];

  /// Bytes in a version, data and correction together.
  static int _total(int v) {
    var n = (16 * v + 128) * v + 64;
    if (v >= 2) {
      final a = v ~/ 7 + 2;
      n -= (25 * a - 10) * a - 55;
      if (v >= 7) n -= 36;
    }
    return n ~/ 8;
  }

  static int _room(int v) => _total(v) - _ecPerBlock[v - 1] * _blocks[v - 1];

  /// Null when [text] is too long.
  static QrCode? of(String text) {
    final bytes = utf8.encode(text);
    for (var v = 1; v <= 10; v++) {
      final count = v < 10 ? 8 : 16;
      if (4 + count + bytes.length * 8 <= _room(v) * 8) {
        return QrCode._(17 + 4 * v).._build(v, bytes, count);
      }
    }
    return null;
  }

  void _build(int v, List<int> bytes, int count) {
    _frame(v);
    _fill(_codewords(v, bytes, count));
    var best = 0, least = 1 << 30;
    for (var m = 0; m < 8; m++) {
      _mask(m);
      _format(m);
      final p = _penalty();
      if (p < least) {
        least = p;
        best = m;
      }
      _mask(m);
    }
    _mask(best);
    _format(best);
  }

  static Uint8List _codewords(int v, List<int> bytes, int count) {
    final bits = <int>[];
    void put(int value, int n) {
      for (var i = n - 1; i >= 0; i--) {
        bits.add(value >> i & 1);
      }
    }

    final room = _room(v);
    put(4, 4);
    put(bytes.length, count);
    for (final b in bytes) {
      put(b, 8);
    }
    put(0, (room * 8 - bits.length).clamp(0, 4));
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final data = [
      for (var i = 0; i < bits.length; i += 8)
        [for (var k = 0; k < 8; k++) bits[i + k]].fold(0, (a, b) => a << 1 | b),
    ];
    for (var pad = 0xEC; data.length < room; pad ^= 0xEC ^ 0x11) {
      data.add(pad);
    }
    // Into blocks (the first ones a byte shorter), each with its correction.
    final n = _blocks[v - 1], ec = _ecPerBlock[v - 1], total = _total(v);
    final short = n - total % n, len = total ~/ n - ec;
    final blocks = <List<int>>[], fixes = <List<int>>[];
    for (var i = 0, at = 0; i < n; i++) {
      final l = len + (i < short ? 0 : 1);
      final b = data.sublist(at, at += l);
      blocks.add(b);
      fixes.add(correction(b, ec));
    }
    return Uint8List.fromList([
      for (var i = 0; i <= len; i++)
        for (final b in blocks)
          if (i < b.length) b[i],
      for (var i = 0; i < ec; i++)
        for (final f in fixes) f[i],
    ]);
  }

  static int _times(int x, int y) {
    var z = 0;
    for (var i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      z ^= (y >> i & 1) * x;
    }
    return z;
  }

  /// Reed-Solomon correction bytes for [data].
  static List<int> correction(List<int> data, int degree) {
    final d = List.filled(degree, 0)..[degree - 1] = 1;
    var root = 1;
    for (var i = 0; i < degree; i++) {
      for (var j = 0; j < degree; j++) {
        d[j] = _times(d[j], root);
        if (j + 1 < degree) d[j] ^= d[j + 1];
      }
      root = _times(root, 2);
    }
    final out = List.filled(degree, 0, growable: true);
    for (final b in data) {
      final f = b ^ out.removeAt(0);
      out.add(0);
      for (var i = 0; i < degree; i++) {
        out[i] ^= _times(d[i], f);
      }
    }
    return out;
  }

  void _set(int x, int y, bool dark) {
    _on[y][x] = dark;
    _fixed[y][x] = true;
  }

  void _frame(int v) {
    for (var i = 0; i < size; i++) {
      _set(6, i, i.isEven);
      _set(i, 6, i.isEven);
    }
    for (final (cx, cy) in [(3, 3), (size - 4, 3), (3, size - 4)]) {
      for (var dy = -4; dy <= 4; dy++) {
        for (var dx = -4; dx <= 4; dx++) {
          final x = cx + dx, y = cy + dy;
          if (x < 0 || y < 0 || x >= size || y >= size) continue;
          final far = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
          _set(x, y, far != 2 && far != 4);
        }
      }
    }
    final at = _alignment(v);
    for (final (i, x) in at.indexed) {
      for (final (j, y) in at.indexed) {
        final corner =
            (i == 0 && (j == 0 || j == at.length - 1)) ||
            (i == at.length - 1 && j == 0);
        if (corner) continue;
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final far = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
            _set(x + dx, y + dy, far != 1);
          }
        }
      }
    }
    _format(0);
    if (v >= 7) {
      var rem = v;
      for (var i = 0; i < 12; i++) {
        rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
      }
      final bits = v << 12 | rem;
      for (var i = 0; i < 18; i++) {
        final a = size - 11 + i % 3, b = i ~/ 3;
        _set(a, b, bits >> i & 1 == 1);
        _set(b, a, bits >> i & 1 == 1);
      }
    }
  }

  List<int> _alignment(int v) {
    if (v == 1) return const [];
    final n = v ~/ 7 + 2;
    final step = (v * 4 + n * 2 + 1) ~/ (n * 2 - 2) * 2;
    return [6, for (var i = n - 2; i >= 0; i--) size - 7 - i * step];
  }

  /// The 15 format bits for error correction M with mask [m].
  static int formatBits(int m) {
    var rem = m;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    return (m << 10 | rem) ^ 0x5412;
  }

  void _format(int m) {
    final bits = formatBits(m);
    bool bit(int i) => bits >> i & 1 == 1;
    for (var i = 0; i <= 5; i++) {
      _set(8, i, bit(i));
    }
    _set(8, 7, bit(6));
    _set(8, 8, bit(7));
    _set(7, 8, bit(8));
    for (var i = 9; i < 15; i++) {
      _set(14 - i, 8, bit(i));
    }
    for (var i = 0; i < 8; i++) {
      _set(size - 1 - i, 8, bit(i));
    }
    for (var i = 8; i < 15; i++) {
      _set(8, size - 15 + i, bit(i));
    }
    _set(8, size - 8, true);
  }

  /// Up and down in pairs of columns from the right, around what's fixed.
  Iterable<(int, int)> _free() sync* {
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var k = 0; k < size; k++) {
        for (var j = 0; j < 2; j++) {
          final x = right - j;
          final up = (right + 1) & 2 == 0;
          final y = up ? size - 1 - k : k;
          if (!_fixed[y][x]) yield (x, y);
        }
      }
    }
  }

  void _fill(Uint8List data) {
    var i = 0;
    for (final (x, y) in _free()) {
      if (i >= data.length * 8) break;
      _on[y][x] = data[i >> 3] >> (7 - (i & 7)) & 1 == 1;
      i++;
    }
  }

  static bool _flips(int m, int x, int y) => switch (m) {
    0 => (x + y) % 2 == 0,
    1 => y % 2 == 0,
    2 => x % 3 == 0,
    3 => (x + y) % 3 == 0,
    4 => (x ~/ 3 + y ~/ 2) % 2 == 0,
    5 => x * y % 2 + x * y % 3 == 0,
    6 => (x * y % 2 + x * y % 3) % 2 == 0,
    _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
  };

  void _mask(int m) {
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (!_fixed[y][x] && _flips(m, x, y)) _on[y][x] = !_on[y][x];
      }
    }
  }

  /// How hard it is to read: long runs, blocks, false corners, imbalance.
  int _penalty() {
    var score = 0, dark = 0;
    for (final turned in [false, true]) {
      bool get(int a, int b) => turned ? _on[b][a] : _on[a][b];
      for (var a = 0; a < size; a++) {
        var run = 1;
        for (var b = 1; b <= size; b++) {
          if (b < size && get(a, b) == get(a, b - 1)) {
            run++;
          } else {
            if (run >= 5) score += run - 2;
            run = 1;
          }
        }
        for (var b = 0; b + 10 < size; b++) {
          const corner = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0];
          var one = true, two = true;
          for (var i = 0; i < 11; i++) {
            final d = get(a, b + i) ? 1 : 0;
            if (d != corner[i]) one = false;
            if (d != corner[10 - i]) two = false;
          }
          if (one) score += 40;
          if (two) score += 40;
        }
      }
    }
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (_on[y][x]) dark++;
        if (x + 1 < size &&
            y + 1 < size &&
            _on[y][x] == _on[y][x + 1] &&
            _on[y][x] == _on[y + 1][x] &&
            _on[y][x] == _on[y + 1][x + 1]) {
          score += 3;
        }
      }
    }
    final off = (dark * 20 - size * size * 10).abs();
    return score + (off / (size * size)).ceil().clamp(1, 10) * 10 - 10;
  }
}
