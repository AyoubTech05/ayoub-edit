import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/widgets.dart';

double meanLuma(Uint8List px) {
  double s = 0;
  int n = 0;
  for (int i = 0; i + 3 < px.length; i += 4) {
    s += 0.2126 * px[i] + 0.7152 * px[i + 1] + 0.0722 * px[i + 2];
    n++;
  }
  return s / n;
}

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('which control lifts the dim photo', () async {
    final Uint8List bytes = File('/tmp/snap/app/photos/ppl_two.jpg').readAsBytesSync();
    ui.Image img = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
    final int long = img.width > img.height ? img.width : img.height;
    final double f = 720 / long;
    final ui.PictureRecorder rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(0, 0, (img.width * f).roundToDouble(), (img.height * f).roundToDouble()),
        Paint()..filterQuality = FilterQuality.high);
    img = await rec.endRecording().toImage((img.width * f).round(), (img.height * f).round());
    final Uint8List src = await rawRgba(img);
    final AiRaster r = aiFromRgba(src, img.width, img.height);
    final double before = meanLuma(src);

    // Fleura's grade, exactly as the tile uses it.
    const List<double> g = <double>[0.0, 0.006, -0.061, -0.04, 0.012, -0.001, 0.8, 0.98, 0.07, 0.023, 0.08, 0.35, 0.62];

    void report(String label, List<double> gg, {bool exposure = true, double amount = 1.0}) {
      final AiRaster o = aiGrade(r, gg, exposure: exposure, amount: amount);
      final Uint8List out = Uint8List(img.width * img.height * 4);
      for (int i = 0, k = 0; i < o.p.length; i += 3, k += 4) {
        for (int c = 0; c < 3; c++) {
          final double v = o.p[i + c] * 255;
          out[k + c] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
        }
        out[k + 3] = 255;
      }
      print('LIFT $label luma ${before.toStringAsFixed(1)} -> ${meanLuma(out).toStringAsFixed(1)}');
    }

    report('as-is full', g);
    report('as-is half', g, amount: 0.5);
    report('no glow full', <double>[...g]..[11] = 0);
    report('no glow half', <double>[...g]..[11] = 0, amount: 0.5);
    report('no fade full', <double>[...g]..[8] = 0);
    report('no fade half', <double>[...g]..[8] = 0, amount: 0.5);
    report('no highlight push full', <double>[...g]..[3] = 0..[4] = 0..[5] = 0);
    report('no highlight push half', <double>[...g]..[3] = 0..[4] = 0..[5] = 0, amount: 0.5);
    report('no exposure full', g, exposure: false);
    report('no exposure half', g, exposure: false, amount: 0.5);
    report('no glow no fade no exposure full', <double>[...g]..[11] = 0..[8] = 0, exposure: false);
  });
}
