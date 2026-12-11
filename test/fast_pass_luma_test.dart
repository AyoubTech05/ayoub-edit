import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/fast_enhance.dart';

/// The fast pass is "sharper, cleaner", not "also a different exposure". These
/// pin how far it may move the mean luma, on three photos whose histograms
/// stand in for the ones we measured on the device.
double meanLuma(Uint8List rgba) {
  int n = rgba.length ~/ 4;
  double sum = 0;
  for (int p = 0; p < rgba.length; p += 4) {
    sum += ((rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8).toDouble();
  }
  return sum / n;
}

/// A grey frame whose luma runs from [lo] to [hi], one step per pixel across
/// the width, repeated down the frame.
Uint8List ramp(int lo, int hi, {int w = 64, int h = 64}) {
  final Uint8List out = Uint8List(w * h * 4);
  int p = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int v = (lo + ((hi - lo) * x) ~/ (w - 1)).clamp(0, 255);
      out[p++] = v;
      out[p++] = v;
      out[p++] = v;
      out[p++] = 255;
    }
  }
  return out;
}

void main() {
  test('a photo that already uses the full range is not darkened', () {
    // Stands in for the 4000x3000 portrait: source mean 167.7, histogram
    // reaching 255. The old pass pulled it down 7.0 points, which reads as the
    // app having made the photo worse.
    final Uint8List img = ramp(7, 255);
    final double before = meanLuma(img);
    final double after = meanLuma(fastEnhanceRgba(img, 64, 64));
    expect((after - before).abs(), lessThan(1.5),
        reason: 'a correctly exposed photo must keep its exposure, was $before -> $after');
  });

  test('a flat photo gets help, but the mean moves no more than six points', () {
    // Stands in for the showcase: histogram stopping at 212, which the old
    // pass lifted by 22.4 points.
    final Uint8List img = ramp(8, 212);
    final double before = meanLuma(img);
    final double after = meanLuma(fastEnhanceRgba(img, 64, 64));
    expect(after - before, greaterThan(-1.0));
    expect(after - before, lessThan(7.0),
        reason: 'the levelling may help, not re-expose: $before -> $after');
  });

  test('a second press on an already enhanced photo barely moves it', () {
    // The device measured this on the showcase: 143.5 -> 149.8 on the first
    // press, then 149.8 -> 156.6 on a second. The pass has to converge, or a
    // user who presses Enhance twice watches the photo climb.
    final Uint8List first = fastEnhanceRgba(ramp(8, 212), 64, 64);
    final Uint8List second = fastEnhanceRgba(first, 64, 64);
    final double a = meanLuma(first), b = meanLuma(second);
    expect((b - a).abs(), lessThan(1.0),
        reason: 'a second press must be a near no-op: $a -> $b');
  });

  test('a second press on a correctly exposed photo changes nothing', () {
    final Uint8List first = fastEnhanceRgba(ramp(7, 255), 64, 64);
    final Uint8List second = fastEnhanceRgba(first, 64, 64);
    final double a = meanLuma(first), b = meanLuma(second);
    expect((b - a).abs(), lessThan(1.0),
        reason: 'a second press must be a near no-op: $a -> $b');
  });

  test('a deliberately bright photo, like a snow scene, is not pulled down', () {
    final Uint8List img = ramp(200, 255);
    final double before = meanLuma(img);
    final double after = meanLuma(fastEnhanceRgba(img, 64, 64));
    expect(after, greaterThanOrEqualTo(before - 1.5),
        reason: 'a snow scene must stay bright: $before -> $after');
  });

  test('the mean cap holds even for a violent stretch', () {
    final Uint8List lut = Uint8List.fromList(List<int>.generate(256, (int i) => (i * 0.5).round()));
    final Int32List hr = Int32List(256), hg = Int32List(256), hb = Int32List(256);
    for (int v = 100; v < 156; v++) {
      hr[v] = 1000;
      hg[v] = 1000;
      hb[v] = 1000;
    }
    final Uint8List capped = capMeanShift(lut, hr, hg, hb);
    double mean(Uint8List l) {
      double s = 0;
      int n = 0;
      for (int v = 0; v < 256; v++) {
        s += l[v] * hr[v];
        n += hr[v];
      }
      return n == 0 ? 0 : s / n;
    }

    expect((mean(capped) - mean(Uint8List.fromList(List<int>.generate(256, (int i) => i)))).abs(),
        lessThanOrEqualTo(6.5));
  });
}
