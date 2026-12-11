// Enhancer halo: the detail pass adds the original's high-frequency signal on
// top of the upscaled image. Without a local clamp a hard edge gets a bright
// line on one side and a dark line on the other. This measures the overshoot in
// levels on a 1024 high-contrast edge and checks fine detail still survives.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Uint8List _edge(int w, int h, int dark, int light, int edgeX, {int soft = 0}) {
  final Uint8List p = Uint8List(w * h * 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      double v = x < edgeX ? dark.toDouble() : light.toDouble();
      if (soft > 0) {
        final double t = ((x - (edgeX - soft)) / (2.0 * soft)).clamp(0.0, 1.0);
        v = dark + (light - dark) * t;
      }
      final int q = (y * w + x) * 4;
      p[q] = v.round();
      p[q + 1] = v.round();
      p[q + 2] = v.round();
      p[q + 3] = 255;
    }
  }
  return p;
}

// The upscale stand-in: bilinear-ish, i.e. an edge that is a little soft. The
// halo comes from the detail pass, not from this, so a blur of the source is a
// fair stand-in for the upscaler.
Uint8List _soft(Uint8List src, int w, int h) {
  final Uint8List o = Uint8List.fromList(src);
  for (int y = 1; y < h - 1; y++) {
    for (int x = 1; x < w - 1; x++) {
      final int p = (y * w + x) * 4;
      for (int c = 0; c < 3; c++) {
        int s = 0;
        for (int dy = -1; dy <= 1; dy++) {
          for (int dx = -1; dx <= 1; dx++) {
            s += src[((y + dy) * w + (x + dx)) * 4 + c];
          }
        }
        o[p + c] = s ~/ 9;
      }
    }
  }
  return o;
}

// Largest value above the light side or below the dark side, in levels.
int _overshoot(Uint8List p, int w, int h, int dark, int light) {
  int m = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int v = p[(y * w + x) * 4];
      if (v > light && v - light > m) m = v - light;
      if (v < dark && dark - v > m) m = dark - v;
    }
  }
  return m;
}

void main() {
  test('1024 hard edge: halo is clamped to the source range', () {
    const int w = 1024, h = 1024, dark = 20, light = 235;
    final Uint8List src = _edge(w, h, dark, light, 512);
    final Uint8List base = _soft(src, w, h);

    final Uint8List raw = Uint8List.fromList(base);
    enhanceDetailBack(src, raw, w, h, clampLocal: false);
    final Uint8List clamped = Uint8List.fromList(base);
    enhanceDetailBack(src, clamped, w, h);

    final int oRaw = _overshoot(raw, w, h, dark, light);
    final int oClamped = _overshoot(clamped, w, h, dark, light);
    // ignore: avoid_print
    print('halo levels: before $oRaw after $oClamped');
    expect(oClamped, lessThanOrEqualTo(1), reason: 'halo after clamp');
    expect(oClamped, lessThan(oRaw), reason: 'clamp must reduce the halo');
  });

  test('1024 soft edge: halo is clamped', () {
    const int w = 1024, h = 256, dark = 30, light = 220;
    final Uint8List src = _edge(w, h, dark, light, 512, soft: 6);
    final Uint8List base = _soft(src, w, h);
    final Uint8List raw = Uint8List.fromList(base);
    enhanceDetailBack(src, raw, w, h, clampLocal: false);
    final Uint8List clamped = Uint8List.fromList(base);
    enhanceDetailBack(src, clamped, w, h);
    final int oRaw = _overshoot(raw, w, h, dark, light);
    final int oClamped = _overshoot(clamped, w, h, dark, light);
    // ignore: avoid_print
    print('soft edge halo levels: before $oRaw after $oClamped');
    expect(oClamped, lessThanOrEqualTo(1));
  });

  test('fine detail survives the clamp', () {
    const int w = 256, h = 64;
    final Uint8List src = _edge(w, h, 160, 160, 0);
    // one-pixel dark line at x=128
    for (int y = 0; y < h; y++) {
      final int q = (y * w + 128) * 4;
      src[q] = 90;
      src[q + 1] = 90;
      src[q + 2] = 90;
    }
    final Uint8List base = Uint8List.fromList(src);
    final Uint8List out = Uint8List.fromList(base);
    enhanceDetailBack(src, out, w, h);
    final int q = ((h ~/ 2) * w + 128) * 4;
    final int q2 = ((h ~/ 2) * w + 129) * 4;
    final int dip = 160 - out[q];
    final int ring = out[q2] - 160;
    // ignore: avoid_print
    print('detail: line $dip levels deep, neighbour +$ring');
    expect(dip, greaterThan(0), reason: 'the line must stay darker than its ground');
    expect(ring, lessThanOrEqualTo(1), reason: 'no bright ring beside fine detail');
  });
}
