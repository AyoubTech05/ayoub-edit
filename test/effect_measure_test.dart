import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:photoedit/widgets.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

double meanLuma(Uint8List px) {
  double s = 0;
  int n = 0;
  for (int i = 0; i + 3 < px.length; i += 4) {
    s += 0.2126 * px[i] + 0.7152 * px[i + 1] + 0.0722 * px[i + 2];
    n++;
  }
  return s / n;
}

int distinctColours(Uint8List px) {
  final Set<int> seen = <int>{};
  for (int i = 0; i + 3 < px.length; i += 4) {
    seen.add((px[i] << 16) | (px[i + 1] << 8) | px[i + 2]);
  }
  return seen.length;
}

double meanAbsDiff(Uint8List a, Uint8List b) {
  double s = 0;
  int n = 0;
  for (int i = 0; i + 3 < a.length; i += 4) {
    for (int c = 0; c < 3; c++) {
      s += (a[i + c] - b[i + c]).abs();
      n++;
    }
  }
  return s / n;
}

Future<void> run(String label, String path, String look) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  ui.Image img = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
  final int long = img.width > img.height ? img.width : img.height;
  if (long > 720) {
    final double f = 720 / long;
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas c = Canvas(rec);
    c.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(0, 0, (img.width * f).roundToDouble(), (img.height * f).roundToDouble()),
        Paint()..filterQuality = FilterQuality.high);
    img = await rec.endRecording().toImage((img.width * f).round(), (img.height * f).round());
  }
  final Uint8List src = await rawRgba(img);
  final AiRaster r = aiFromRgba(src, img.width, img.height);
  final Stopwatch sw = Stopwatch()..start();
  final AiRaster o = effectRecipeFor(look)(r);
  final AiRaster half = aiGrade(r, _gradeOf(look), amount: 0.5);
  final int ms = sw.elapsedMilliseconds;
  final Uint8List out = Uint8List(img.width * img.height * 4);
  for (int i = 0, k = 0; i < o.p.length; i += 3, k += 4) {
    for (int c = 0; c < 3; c++) {
      final double v = o.p[i + c] * 255;
      out[k + c] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
    }
    out[k + 3] = 255;
  }
  final Uint8List hout = Uint8List(img.width * img.height * 4);
  for (int i = 0, k = 0; i < half.p.length; i += 3, k += 4) {
    for (int c = 0; c < 3; c++) {
      final double v = half.p[i + c] * 255;
      hout[k + c] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
    }
    hout[k + 3] = 255;
  }
  print('EFFHALF $label $look luma ${meanLuma(src).toStringAsFixed(1)} -> ${meanLuma(hout).toStringAsFixed(1)} mad ${meanAbsDiff(src, hout).toStringAsFixed(2)}');
  print('EFF $label $look ${img.width}x${img.height} ms=$ms '
      'luma ${meanLuma(src).toStringAsFixed(1)} -> ${meanLuma(out).toStringAsFixed(1)} '
      'mad ${meanAbsDiff(src, out).toStringAsFixed(2)} '
      'colours ${distinctColours(src)} -> ${distinctColours(out)}');
}

List<double> _gradeOf(String look) => look == 'Fleura'
    ? <double>[0.0, 0.006, -0.061, -0.04, 0.012, -0.001, 0.8, 0.98, 0.07, 0.023, 0.08, 0.35, 0.62]
    : <double>[0.017, -0.006, 0.011, -0.115, 0.029, 0.053, 0.90, 1.05, 0.07, -0.1, 0.08, 0.08, 0.42];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('effect numbers', () async {
    for (final String look in <String>['Fleura', 'Sunbay']) {
      await run('dim', '/tmp/snap/app/photos/ppl_two.jpg', look);
      await run('bright', '/tmp/snap/app/photos/scenery.jpg', look);
    }
  });
}
