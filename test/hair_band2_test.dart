import 'dart:async';
import 'dart:io';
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

double _l(Uint8List px, int w, int x, int y) {
  final int p = (y * w + x) * 4;
  return 0.299 * px[p] + 0.587 * px[p + 1] + 0.114 * px[p + 2];
}

void main() {
  test('disc banding', () async {
    const String photo = '/tmp/snap/app/photos/ppl_hair.jpg';
    final Uint8List px0 = await _decode(photo);
    const int w = 683;
    final int h = px0.length ~/ (w * 4);
    const int cx = 376, cy = 62;
    final Float32List hair = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final double l = _l(px0, w, x, y);
        final bool face = x > 290 && x < 490 && y > 140 && y < 420;
        if (l < 120 && y < 680 && !face) hair[y * w + x] = 1;
      }
    }
    final Uint8List stroke = Uint8List(w * h);
    for (int dy = -30; dy <= 30; dy++) {
      for (int dx = -30; dx <= 30; dx++) {
        if (dx * dx + dy * dy > 900) continue;
        stroke[(cy + dy) * w + cx + dx] = 1;
      }
    }
    for (final List<Object> v in <List<Object>>[
      <Object>['disc+hair', true],
      <Object>['disc only', false],
    ]) {
      final bool useHair = v[1] as bool;
      final RecolourResult r = recolourMasked(px0, w, h, stroke, 60, 138, 143, 152, 1.0,
          hair: useHair ? hair : null, hw: w, hh: h, hairIsTarget: true,
          useSimilarity: false, moveLuma: true);
      double sv = 0, sh = 0;
      int nv = 0, nh = 0;
      for (int y = cy - 20; y <= cy + 20; y++) {
        for (int x = cx - 20; x <= cx + 20; x++) {
          sv += (_l(r.px, w, x, y) - _l(r.px, w, x, y - 1)).abs();
          sh += (_l(r.px, w, x, y) - _l(r.px, w, x - 1, y)).abs();
          nv++;
          nh++;
        }
      }
      print('${v[0]}: vertical ${(sv / nv).toStringAsFixed(2)}, '
          'horizontal ${(sh / nh).toStringAsFixed(2)}');
      for (int y = cy - 6; y <= cy + 6; y++) {
        final StringBuffer sb = StringBuffer('y${y - cy}: ');
        for (int x = cx - 3; x <= cx + 3; x++) {
          sb.write('${_l(r.px, w, x, y).round().toString().padLeft(4)} ');
        }
        sb.write(' | before: ');
        for (int x = cx - 3; x <= cx + 3; x++) {
          sb.write('${_l(px0, w, x, y).round().toString().padLeft(4)} ');
        }
        print(sb.toString());
      }
    }
  });
}
