import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

// Fade width per side, in pixels, from alpha 255 to alpha 0, for a stroke that
// is as wide as the brush and for a stroke thinner than the brush.
void main() {
  for (final int discR in <int>[60, 40]) {
    test('ramp profile at brush 120, stroke radius $discR', () {
      const int w = 600, h = 400, brushPx = 120;
      final Uint8List stroke = Uint8List(w * h);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int dx = x - 300, dy = y - 200;
          if (dx * dx + dy * dy <= discR * discR) stroke[y * w + x] = 1;
        }
      }
      final Float32List soft = strokeCoverage(stroke, w, h, (brushPx * 0.10).round());
      final int yc = 200;
      int firstFull = -1, lastFull = -1, firstAny = -1, lastAny = -1;
      final List<int> prof = <int>[];
      for (int x = 200; x < 400; x++) {
        final int a = (soft[yc * w + x] * 255).round();
        prof.add(a);
        if (a > 0 && firstAny < 0) firstAny = x;
        if (a >= 255 && firstFull < 0) firstFull = x;
        if (a >= 255) lastFull = x;
        if (a > 0) lastAny = x;
      }
      // ignore: avoid_print
      print('disc r=$discR brush $brushPx: alpha 0->255 over ${firstFull - firstAny} px, '
          '255->0 over ${lastAny - lastFull} px, peak ${prof.reduce((a, b) => a > b ? a : b)}');
    });
  }
}
