import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/widgets.dart';

double meanLuma(Uint8List px) {
  double s = 0; int n = 0;
  for (int i = 0; i + 3 < px.length; i += 4) { s += 0.2126 * px[i] + 0.7152 * px[i+1] + 0.0722 * px[i+2]; n++; }
  return s / n;
}
double mad(Uint8List a, Uint8List b) {
  double s = 0; int n = 0;
  for (int i = 0; i + 3 < a.length; i += 4) { for (int c = 0; c < 3; c++) { s += (a[i+c]-b[i+c]).abs(); n++; } }
  return s / n;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Fleura at full size on the dim photo', () async {
    for (final String path in <String>['/tmp/snap/app/photos/ppl_two.jpg', '/tmp/snap/big12mp.jpg']) {
      final Uint8List bytes = File(path).readAsBytesSync();
      final ui.Image img = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
      final Uint8List src = await rawRgba(img);
      final AiRaster r = aiFromRgba(src, img.width, img.height);
      final Stopwatch sw = Stopwatch()..start();
      final AiRaster o = effectRecipeFor('Fleura')(r);
      final Uint8List out = Uint8List(img.width * img.height * 4);
      for (int i = 0, k = 0; i < o.p.length; i += 3, k += 4) {
        for (int c = 0; c < 3; c++) { final double v = o.p[i+c]*255; out[k+c] = v < 0 ? 0 : (v > 255 ? 255 : v.round()); }
        out[k+3] = 255;
      }
      print('FULL ${img.width}x${img.height} ms=${sw.elapsedMilliseconds} luma ${meanLuma(src).toStringAsFixed(1)} -> ${meanLuma(out).toStringAsFixed(1)} mad ${mad(src, out).toStringAsFixed(2)}');
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
