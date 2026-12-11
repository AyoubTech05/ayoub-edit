import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/quick_tools.dart';

/// Flash fill and Backlight Fix build their subject mask from a box maximum.
/// The old one walked the whole window per pixel (radius ~150 at save size).
/// The linear version must give exactly the same numbers.
Float32List naive(Float32List s, int w, int h, int rad) {
  final Float32List o = Float32List(w * h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      double m = -1;
      for (int yy = math.max(0, y - rad); yy <= math.min(h - 1, y + rad); yy++) {
        for (int xx = math.max(0, x - rad); xx <= math.min(w - 1, x + rad); xx++) {
          if (s[yy * w + xx] > m) m = s[yy * w + xx];
        }
      }
      o[y * w + x] = m;
    }
  }
  return o;
}

void main() {
  test('toneBoxMax equals the brute-force window maximum', () {
    final math.Random r = math.Random(7);
    for (final List<int> c in <List<int>>[
      <int>[1, 1, 3], <int>[17, 9, 1], <int>[23, 31, 4], <int>[40, 12, 40], <int>[9, 50, 7],
    ]) {
      final int w = c[0], h = c[1], rad = c[2];
      final Float32List s = Float32List(w * h);
      for (int i = 0; i < s.length; i++) {
        s[i] = r.nextDouble();
      }
      expect(toneBoxMax(s, w, h, rad), naive(s, w, h, rad), reason: '${w}x$h r$rad');
    }
  });

  test('toneBoxMax at save-size radius finishes quickly', () {
    final Float32List s = Float32List(1200 * 900);
    for (int i = 0; i < s.length; i++) {
      s[i] = (i * 37 % 255) / 255.0;
    }
    final Stopwatch sw = Stopwatch()..start();
    toneBoxMax(s, 1200, 900, 60);
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });
}
