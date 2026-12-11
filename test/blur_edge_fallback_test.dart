// Blur background on an unsure detection. Two fallbacks the lens path lost:
// when the subject has no solid interior in reach, the edge colour lookup has
// no value and the edge used to composite toward black; and when nothing in
// the frame counts as background, the blurred background used to render black.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Uint8List _grey(int w, int h, int v) {
  final Uint8List rgba = Uint8List(w * h * 4);
  for (int i = 0; i < w * h; i++) {
    rgba[i * 4] = v;
    rgba[i * 4 + 1] = v;
    rgba[i * 4 + 2] = v;
    rgba[i * 4 + 3] = 255;
  }
  return rgba;
}

void main() {
  test('a flat half-mask on a grey photo renders grey, not black', () {
    // Nothing is clean subject and nothing is clean background: the blurred
    // background of a uniform scene is that same scene.
    const int w = 64, h = 64;
    final Float32List mask = Float32List(w * h)..fillRange(0, w * h, 0.5);
    final Uint8List out =
        p8RenderLens(P8Img(w, h, _grey(w, h, 200)), mask, w, h, 1.0, 0.0);
    int mn = 255;
    double sum = 0;
    for (int i = 0; i < w * h; i++) {
      final int v = out[i * 4];
      if (v < mn) mn = v;
      sum += v;
    }
    print('flat half-mask on grey 200: min $mn, mean ${(sum / (w * h)).toStringAsFixed(1)}');
    expect(mn, greaterThan(150),
        reason: 'a uniform photo must survive the blur at any mask');
  });

  test('a faint detection keeps the photo’s own colour', () {
    // The model is unsure everywhere (mask peaks at 0.55): no pixel reaches
    // the solid-interior threshold, so the edge colour lookup has nothing to
    // spread. The subject must keep its own colour, not collapse toward black.
    const int w = 64, h = 64;
    final Float32List mask = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final double d2 = math.pow(x - 32, 2) + math.pow(y - 32, 2).toDouble();
        mask[y * w + x] = 0.55 * math.exp(-d2 / 200);
      }
    }
    final Uint8List out =
        p8RenderLens(P8Img(w, h, _grey(w, h, 200)), mask, w, h, 1.0, 0.0);
    final int centre = out[(32 * w + 32) * 4];
    int mn = 255;
    for (int i = 0; i < w * h; i++) {
      if (out[i * 4] < mn) mn = out[i * 4];
    }
    print('faint blob on grey 200: centre $centre, min $mn');
    expect(centre, greaterThan(150));
    expect(mn, greaterThan(120));
  });
}
