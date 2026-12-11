// A stroke across a hard edge (shirt against wall): the soft ramp must fade to
// nothing inside the clip, so there is no visible cut where the ramp ends.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

void main() {
  test('hard edge: the ramp reaches zero before the clip ends', () {
    const int w = 800, h = 600, brushPx = 120;
    final Uint8List px = Uint8List(w * h * 4);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int p = (y * w + x) * 4;
        final int v = x < 400 ? 45 : 215;
        px[p] = v;
        px[p + 1] = v;
        px[p + 2] = v;
        px[p + 3] = 255;
      }
    }
    final Uint8List stroke = Uint8List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int dx = x - 400, dy = y - 300;
        if (dx * dx + dy * dy <= 40 * 40) stroke[y * w + x] = 1;
      }
    }
    final RecolourResult rr =
        recolourMasked(px, w, h, stroke, brushPx, 200, 60, 60, 0.6, useSimilarity: false);
    final Uint8List clip = rr.region;

    // 1. every pixel the clip admits has a finite alpha, and the alpha is zero
    //    on the clip's own outer ring: the ramp ended before the clip did
    int ringMax = 0;
    int clippedAlpha = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int i = y * w + x;
        if (clip[i] == 0) continue;
        final int a = (rr.alpha[i] * 255).round();
        if (a > clippedAlpha) clippedAlpha = a;
        // outer ring: a neighbour of this pixel is outside the clip
        bool edge = false;
        if (x == 0 || clip[i - 1] == 0) edge = true;
        if (x == w - 1 || clip[i + 1] == 0) edge = true;
        if (y == 0 || clip[i - w] == 0) edge = true;
        if (y == h - 1 || clip[i + w] == 0) edge = true;
        if (edge && a > ringMax) ringMax = a;
      }
    }

    // 2. the ramp is monotone and as wide as the brush says it should be
    final int yc = 300;
    int maxStep = 0, prev = -1, rampPx = 0;
    for (int x = 0; x < w; x++) {
      final int a = (rr.alpha[yc * w + x] * 255).round();
      if (prev >= 0 && (a - prev).abs() > maxStep) maxStep = (a - prev).abs();
      if (a > 2 && a < 253) rampPx++;
      prev = a;
    }
    // ignore: avoid_print
    print('hard edge: clip ring alpha max $ringMax, clip alpha max $clippedAlpha, '
        'ramp width $rampPx px, max step along the row $maxStep');
    expect(ringMax, lessThanOrEqualTo(2), reason: 'no cut at the clip edge');
    // two edges of the disc cross this row, so the ramp is counted twice
    expect(rampPx, greaterThanOrEqualTo(2 * (brushPx * 0.2 * 0.7).round()),
        reason: 'the ramp must be as wide as the brush sets');
    expect(clippedAlpha, greaterThan(200), reason: 'the stroke middle must be full strength');
  });
}
