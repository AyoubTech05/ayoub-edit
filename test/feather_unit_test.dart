import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('feather keeps a wide plateau at full strength', () {
    const int w = 1000, h = 1000, fr = 50;
    final Uint8List mask = Uint8List(w * h * 4);
    for (int y = 300; y < 700; y++) {
      for (int x = 300; x < 700; x++) {
        mask[(y * w + x) * 4 + 3] = 255;
      }
    }
    final Uint8List a = featherAlpha(mask, w, h, fr);
    final int centre = a[500 * w + 500];
    int peak = 0;
    for (int i = 0; i < w * h; i++) {
      if (a[i] > peak) peak = a[i];
    }
    // ignore: avoid_print
    print('feather plateau: centre $centre peak $peak');
    expect(centre, 255);
  });
}
