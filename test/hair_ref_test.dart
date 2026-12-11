// Does the hair reference come from the hair under the stroke instead of the
// background the brush also caught? Real recolour, real masks.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

Future<Uint8List> _decode(String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
  final ui.Image im = (await c.getNextFrame()).image;
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Uint8List.fromList(bd!.buffer.asUint8List());
}

Float32List _mask(String path) {
  final Uint8List b = File(path).readAsBytesSync();
  final Float32List f = Float32List(b.length ~/ 4);
  final ByteData bd = ByteData.sublistView(b);
  for (int i = 0; i < f.length; i++) {
    f[i] = bd.getFloat32(i * 4, Endian.little);
  }
  return f;
}

Uint8List _stroke(int w, int h, List<List<double>> segs, double r) {
  final Uint8List s = Uint8List(w * h);
  for (final List<double> g in segs) {
    final double x0 = g[0], y0 = g[1], x1 = g[2], y1 = g[3];
    final int n = (math.max((x1 - x0).abs(), (y1 - y0).abs()) ~/ 20) + 1;
    for (int i = 0; i <= n; i++) {
      final double t = i / n;
      final double cx = x0 + (x1 - x0) * t, cy = y0 + (y1 - y0) * t;
      final int yA = math.max(0, (cy - r).floor()), yB = math.min(h, (cy + r).ceil());
      final int xA = math.max(0, (cx - r).floor()), xB = math.min(w, (cx + r).ceil());
      for (int y = yA; y < yB; y++) {
        for (int x = xA; x < xB; x++) {
          final double dx = x - cx, dy = y - cy;
          if (dx * dx + dy * dy <= r * r) s[y * w + x] = 1;
        }
      }
    }
  }
  return s;
}

double _luma(num r, num g, num b) => 0.299 * r + 0.587 * g + 0.114 * b;

void _report(String tag, Uint8List px, Uint8List out, int w, int h, Uint8List stroke,
    Float32List mask, int mw, int mh) {
  double r = 0, g = 0, b = 0, br = 0, bg = 0, bb = 0;
  int n = 0;
  final List<double> lumas = <double>[];
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      if (stroke[i] == 0) continue;
      final double fx = (x / w) * (mw - 1), fy = (y / h) * (mh - 1);
      final int x0 = fx.floor().clamp(0, mw - 1), y0 = fy.floor().clamp(0, mh - 1);
      final int x1 = (x0 + 1).clamp(0, mw - 1), y1 = (y0 + 1).clamp(0, mh - 1);
      final double tx = fx - x0, ty = fy - y0;
      final double hm = (mask[y0 * mw + x0] * (1 - tx) + mask[y0 * mw + x1] * tx) * (1 - ty) +
          (mask[y1 * mw + x0] * (1 - tx) + mask[y1 * mw + x1] * tx) * ty;
      if (hm < 0.5) continue;
      n++;
      r += out[i * 4];
      g += out[i * 4 + 1];
      b += out[i * 4 + 2];
      br += px[i * 4];
      bg += px[i * 4 + 1];
      bb += px[i * 4 + 2];
      lumas.add(_luma(out[i * 4], out[i * 4 + 1], out[i * 4 + 2]));
    }
  }
  if (n == 0) {
    print('$tag: no hair pixels under the stroke');
    return;
  }
  final double mean = lumas.reduce((double a, double b) => a + b) / lumas.length;
  double var2 = 0;
  for (final double l in lumas) {
    var2 += (l - mean) * (l - mean);
  }
  final double sd = math.sqrt(var2 / lumas.length);
  print('$tag: hair px $n  before ${(br / n).toStringAsFixed(0)},${(bg / n).toStringAsFixed(0)},${(bb / n).toStringAsFixed(0)}'
      '  after ${(r / n).toStringAsFixed(0)},${(g / n).toStringAsFixed(0)},${(b / n).toStringAsFixed(0)}'
      '  after luma ${mean.toStringAsFixed(0)} sd ${sd.toStringAsFixed(1)}');
}

void main() {
  test('hair reference: hair under the stroke, not the background', () async {
    final Uint8List big = await _decode('/tmp/snap/big12mp.jpg');
    const int bw = 4000, bh = 3000;
    final Float32List bm = _mask('/tmp/snap/measure/big_frame.f32');
    final Uint8List st1 = _stroke(bw, bh, <List<double>>[
      <double>[900, 150, 2400, 300],
      <double>[800, 400, 950, 1500],
    ], 160);
    final RecolourResult a = recolourMasked(big, bw, bh, st1, 320, 138, 143, 152, 1.0,
        hair: bm, hw: 1024, hh: 768, hairIsTarget: true, useSimilarity: false, moveLuma: true);
    _report('A big12mp hair+background stroke', big, a.px, bw, bh, st1, bm, 1024, 768);

    final Uint8List st2 = _stroke(bw, bh, <List<double>>[<double>[300, 2400, 3600, 2700]], 120);
    final RecolourResult b = recolourMasked(big, bw, bh, st2, 240, 138, 143, 152, 1.0,
        hair: bm, hw: 1024, hh: 768, hairIsTarget: true, useSimilarity: false, moveLuma: true);
    print('B big12mp background-only stroke: region ${b.regionPx} px');

    final Uint8List ppl = await _decode('/tmp/snap/app/photos/ppl_hair.jpg');
    const int pw = 683, ph = 1024;
    final Float32List pm = _mask('/tmp/snap/measure/ppl_frame.f32');
    final Uint8List st3 = _stroke(pw, ph, <List<double>>[
      <double>[330, 90, 330, 300],
      <double>[300, 380, 330, 760],
    ], 45);
    final RecolourResult c = recolourMasked(ppl, pw, ph, st3, 90, 138, 143, 152, 1.0,
        hair: pm, hw: 683, hh: 1024, hairIsTarget: true, useSimilarity: false, moveLuma: true);
    _report('C portrait dark hair', ppl, c.px, pw, ph, st3, pm, 683, 1024);

    final Uint8List bl = await _decode('/tmp/snap/measure/blonde.jpg');
    final Float32List blm = _mask('/tmp/snap/measure/blonde.f32');
    final RecolourResult d = recolourMasked(bl, pw, ph, st3, 90, 138, 143, 152, 1.0,
        hair: blm, hw: 683, hh: 1024, hairIsTarget: true, useSimilarity: false, moveLuma: true);
    _report('D portrait lighter hair', bl, d.px, pw, ph, st3, blm, 683, 1024);
  }, timeout: const Timeout(Duration(minutes: 12)));
}
