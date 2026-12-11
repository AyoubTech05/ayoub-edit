// Blur background: the Soft edge slider was dead in blur mode - p8RenderLens
// accepted softness and never used it, so both ends of the slider rendered the
// same pixels. p8FeatherMatte now feathers the refined matte and the render
// honours it.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Float32List _stepAlpha(int w, int h) {
  final Float32List a = Float32List(w * h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      a[y * w + x] = x < w / 2 ? 1.0 : 0.0;
    }
  }
  return a;
}

int _band(Float32List a) {
  int n = 0;
  for (int i = 0; i < a.length; i++) {
    if (a[i] > 0.05 && a[i] < 0.95) n++;
  }
  return n;
}

void main() {
  test('softness 0 keeps the refined matte exactly', () {
    const int w = 128, h = 64;
    final Float32List a = _stepAlpha(w, h);
    final Float32List out = p8FeatherMatte(a, w, h, 0.0);
    for (int i = 0; i < w * h; i++) {
      expect(out[i], a[i]);
    }
  });

  test('more softness means a wider edge', () {
    const int w = 128, h = 64;
    final Float32List a = _stepAlpha(w, h);
    final int b0 = _band(p8FeatherMatte(a, w, h, 0.0));
    final int b03 = _band(p8FeatherMatte(a, w, h, 0.3));
    final int b1 = _band(p8FeatherMatte(a, w, h, 1.0));
    print('edge band at softness 0 / 0.3 / 1.0: $b0 / $b03 / $b1 px');
    expect(b0, 0);
    expect(b03, greaterThan(b0));
    expect(b1, greaterThan(b03));
  });

  test('the blur render honours the soft edge slider', () {
    const int w = 96, h = 96;
    final Uint8List rgba = Uint8List(w * h * 4);
    final Float32List mask = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int i = (y * w + x) * 4;
        final int v = x < w / 2 ? 30 : 220;
        rgba[i] = v;
        rgba[i + 1] = v;
        rgba[i + 2] = v;
        rgba[i + 3] = 255;
        mask[y * w + x] = x < w / 2 ? 1.0 : 0.0;
      }
    }
    final P8Img im = P8Img(w, h, rgba);
    final Uint8List firm = p8RenderLens(im, mask, w, h, 1.0, 0.0);
    final Uint8List soft = p8RenderLens(im, mask, w, h, 1.0, 1.0);
    int diff = 0;
    for (int i = 0; i < w * h * 4; i++) {
      if ((firm[i] - soft[i]).abs() > 2) diff++;
    }
    print('bytes changed by the soft edge slider: $diff');
    expect(diff, greaterThan(200),
        reason: 'a live slider must change the rendered pixels');
  });
}
