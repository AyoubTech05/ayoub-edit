import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Uint8List _photo(int w, int h) {
  final Uint8List rgba = Uint8List(w * h * 4);
  for (int i = 0; i < w * h; i++) {
    rgba[i * 4] = (i * 7) & 0xff;
    rgba[i * 4 + 1] = (i * 13) & 0xff;
    rgba[i * 4 + 2] = (i * 29) & 0xff;
    rgba[i * 4 + 3] = 255;
  }
  return rgba;
}

void main() {
  const int w = 60, h = 40;

  test('visible share matches a clean high-confidence mask', () {
    // Subject rect x 10..29, y 10..29 at 0.9: 20x20 = 16.7% of the frame.
    // The matte chain erodes the border slightly, so allow a few percent.
    final Float32List mask = Float32List(w * h);
    for (int y = 10; y < 30; y++) {
      for (int x = 10; x < 30; x++) {
        mask[y * w + x] = 0.9;
      }
    }
    final double share =
        p8VisibleCutShare(_photo(w, h), w, h, mask, w, h, 0.5);
    expect(share, closeTo(1 / 6, 0.04));
  });

  test('the trap: mid-confidence everywhere fills the screen', () {
    // Person rect at 0.9, everything else at 0.55: a >0.5 "opaque" metric
    // reads 17%, a regions log at 0.6 shows one small region - and the screen
    // shows the WHOLE photo, because 0.55 renders near-opaque.
    final Float32List mask = Float32List(w * h);
    mask.fillRange(0, mask.length, 0.55);
    for (int y = 10; y < 30; y++) {
      for (int x = 10; x < 30; x++) {
        mask[y * w + x] = 0.9;
      }
    }
    final double share =
        p8VisibleCutShare(_photo(w, h), w, h, mask, w, h, 0.5);
    expect(share, greaterThan(0.95));
    // ...while the confidence view of the same mask says one 17% region.
    final List<P8MaskRegion> regions = p8MeasureRegions(mask, w, h, at: 0.6);
    expect(regions, hasLength(1));
    expect(regions.single.frameShare, closeTo(1 / 6, 0.03));
  });

  test('empty mask shows nothing', () {
    final Float32List mask = Float32List(w * h);
    final double share =
        p8VisibleCutShare(_photo(w, h), w, h, mask, w, h, 0.5);
    expect(share, 0.0);
  });

  test('a genuinely 69% mask keeps about 69% of the screen', () {
    // The mask-log case: high confidence over 69% of the frame cannot render
    // as a clean cutout; the visible share must agree with the log.
    final Float32List mask = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < (w * 0.69).round(); x++) {
        mask[y * w + x] = 0.95;
      }
    }
    final double share =
        p8VisibleCutShare(_photo(w, h), w, h, mask, w, h, 0.5);
    expect(share, greaterThan(0.60));
    expect(share, lessThan(0.80));
  });
}
